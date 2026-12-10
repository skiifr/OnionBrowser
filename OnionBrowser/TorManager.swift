//
//  TorManager.swift
//  Orbot
//
//  Created by Benjamin Erhart on 17.05.21.
//  Copyright © 2021 Guardian Project. All rights reserved.
//

import NetworkExtension
import CTor
import IPtProxyUI_iOS
import Network


class TorManager {

	enum Status: String, Codable {
		case stopped = "stopped"
		case starting = "starting"
		case started = "started"
	}

	enum Errors: Error, LocalizedError {
		case noTorController
		case cookieUnreadable
		case noSocksAddr
		case smartConnectFailed
		case bootstrapTimeout
		case bootstrapInProgress
		case unsupportedOS

		var errorDescription: String? {
			switch self {

			case .noTorController:
				return "No Tor controller"

			case .cookieUnreadable:
				return "Tor cookie unreadable"

			case .noSocksAddr:
				return "No SOCKS port"

			case .smartConnectFailed:
				return "Smart Connect failed"
			case .bootstrapTimeout:
				return "Tor bootstrap timed out"
			case .bootstrapInProgress:
				return "Tor bootstrap already in progress"
			case .unsupportedOS:
				return "This build requires iOS 27 or later"
			}
		}
	}

	static let shared = TorManager()

	static let localhost = "127.0.0.1"

	var status: Status {
		if !torRunning {
			return .stopped
		}

		if (torController?.isConnected ?? false) && torSocks5 != nil {
			return .started
		}

		return .starting
	}

	private let proxyLock = NSLock()
	private var proxyEndpoint: Network.NWEndpoint?
	private final class WeakSession {
		weak var value: URLSession?
		init(_ value: URLSession) { self.value = value }
	}
	private var nativeSessions: [WeakSession] = []

	var torSocks5: Network.NWEndpoint? {
		proxyLock.lock(); defer { proxyLock.unlock() }
		return proxyEndpoint
	}

	private func publishEndpoint(_ endpoint: Network.NWEndpoint) {
		proxyLock.lock(); defer { proxyLock.unlock() }
		proxyEndpoint = endpoint
	}

	private func retireEndpoint() {
		proxyLock.lock()
		proxyEndpoint = nil
		let sessions = nativeSessions.compactMap { $0.value }
		nativeSessions.removeAll()
		proxyLock.unlock()
		for session in sessions { session.invalidateAndCancel() }
	}

	private var lifecycleGeneration: UInt64 = 0

	@MainActor
	private func checkGeneration(_ generation: UInt64) throws {
		guard lifecycleGeneration == generation else { throw CancellationError() }
		try Task.checkCancellation()
	}

	private var torThread: Thread?

	private var torController: TorController?

	private var torConf: TorConfiguration?

	private var torRunning: Bool {
		 (torThread?.isExecuting ?? false) && (torConf?.isLocked ?? false)
	}

	private var transport = Transport.none

	private var ipStatus = IpSupport.Status.unavailable

	// Exactly one result owns the continuation, even if completion precedes installation.
	private final class BootstrapWaiter: @unchecked Sendable {
		private let lock = NSLock()
		private var result: Result<Void, Error>?
		private var continuation: CheckedContinuation<Void, Error>?

		func install(_ c: CheckedContinuation<Void, Error>) {
			lock.lock()
			if let result {
				lock.unlock()
				c.resume(with: result)
			} else {
				continuation = c
				lock.unlock()
			}
		}

		func finish(_ value: Result<Void, Error>) {
			lock.lock()
			guard result == nil else { lock.unlock(); return }
			result = value
			let c = continuation
			continuation = nil
			lock.unlock()
			c?.resume(with: value)
		}
	}

	private let bootstrapLock = NSLock()
	private var pendingBootstrap: BootstrapWaiter?

	private func beginBootstrap() throws -> BootstrapWaiter {
		bootstrapLock.lock(); defer { bootstrapLock.unlock() }
		guard pendingBootstrap == nil else { throw Errors.bootstrapInProgress }
		let waiter = BootstrapWaiter()
		pendingBootstrap = waiter
		return waiter
	}

	private func endBootstrap(_ waiter: BootstrapWaiter) {
		bootstrapLock.lock(); defer { bootstrapLock.unlock() }
		if pendingBootstrap === waiter { pendingBootstrap = nil }
	}

	private func cancelBootstrap() {
		bootstrapLock.lock()
		let waiter = pendingBootstrap
		bootstrapLock.unlock()
		waiter?.finish(.failure(CancellationError()))
	}

	private var progressObs: Any?
	private var establishedObs: Any?
	private var diagnosticObs: Any?
	private var diagnosticAdded = Set<String>()


	private init() {
		IpSupport.shared.start({ [weak self] status in
#if POW_LAB
			Task { @MainActor [weak self] in self?.ipStatus = status }
#else
			self?.ipStatus = status

			if (self?.torRunning ?? false) && (self?.torController?.isConnected ?? false) {
				self?.torController?.setConfs(status.torConf(self?.transport ?? .none, Transport.asConf))
				{ success, error in
					if let error = error {
						self?.log("error: \(error)")
					}

					self?.torController?.resetConnection()
				}
			}
#endif
		})
	}

	@MainActor
	func start(_ transport: Transport,
			   _ progressCallback: @escaping (_ progress: Int?, _ summary: String?) -> Void) async throws
	{
#if POW_LAB
		guard #available(iOS 27.0, *) else { throw Errors.unsupportedOS }
#endif
#if POW_LAB
		if status == .started { return }
#endif
		let waiter = try beginBootstrap()
		defer { endBootstrap(waiter) }
		let generation = lifecycleGeneration
		do {
		self.transport = transport

		if !torRunning {
			try startTransport()

			torConf = getTorConf()

//			if let debug = torConf?.compile().joined(separator: ", ") {
//				Log.debug(for: Self.self, debug)
//			}

			torThread = TorThread(configuration: torConf)

			torThread?.start()
		}
		else {
			try await updateConfig(transport)
		}

			try await Task.sleep(nanoseconds: UInt64(0.65 * Double(NSEC_PER_SEC)))
			try checkGeneration(generation)

			if torController == nil, let url = torConf?.controlPortFile {
				torController = TorController(controlPortFile: url)
			}

			guard let torController else {
				log("#startTunnel error=\(Errors.noTorController)")

				throw Errors.noTorController
			}

			if !torController.isConnected {
				var err: Error? = nil

				// Why did this become unstable?
				for _ in 0 ..< 3 {
					try checkGeneration(generation)
					do {
						err = nil
						try torController.connect()
						break
					}
					catch let error {
						log("#startTunnel error=\(error)")
						err = error

						try? await Task.sleep(nanoseconds: UInt64(0.25 * Double(NSEC_PER_SEC)))
					}
				}

				if let err {
					throw err
				}
			}

			var cookie: Data? = nil

			// Why did this become unstable?
			for _ in 0 ..< 3 {
				try checkGeneration(generation)
				cookie = torConf?.cookie

				if cookie != nil {
					break
				}

				try? await Task.sleep(nanoseconds: UInt64(0.25 * Double(NSEC_PER_SEC)))
			}

			guard let cookie = cookie else {
				self.log("#startTunnel cookie unreadable")

				throw Errors.cookieUnreadable
			}

			try checkGeneration(generation)
			try await torController.authenticate(with: cookie)
			try checkGeneration(generation)

			torController.removeObserver(progressObs)
			progressObs = torController.addObserver(forStatusEvents: {
				(type, severity, action, arguments) -> Bool in

				if type == "STATUS_CLIENT" && action == "BOOTSTRAP" {
					self.log("#startTunnel arguments=\(arguments?.description ?? "(nil)")")

					var progress: Int? = nil

					if let p = arguments?["PROGRESS"] {
						progress = Int(p)
					}

					if let progress { PoWDiagnostics.shared.record("Tor bootstrap \(progress)%") }
					let summary = arguments?["SUMMARY"]
					let reportedProgress = progress
					Task { @MainActor in
						guard self.lifecycleGeneration == generation else { return }
						progressCallback(reportedProgress, summary)
					}

					return true
				}

				return false
			})

			torController.removeObserver(establishedObs)
			let timeout = Task {
				do {
					try await Task.sleep(nanoseconds: 120_000_000_000)
					waiter.finish(.failure(Errors.bootstrapTimeout))
				} catch { }
			}
			defer { timeout.cancel() }
			try await withTaskCancellationHandler {
				try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
					waiter.install(continuation)
					establishedObs = torController.addObserver(forCircuitEstablished: { established in
						if established { waiter.finish(.success(())) }
					})
					Task { @MainActor in
						let status = await torController.info(forKeys: ["status/circuit-established"])
						if status.first == "1" { waiter.finish(.success(())) }
					}
				}
			} onCancel: {
				waiter.finish(.failure(CancellationError()))
			}
			try checkGeneration(generation)
			guard self.torController === torController else { throw CancellationError() }

			torController.removeObserver(establishedObs)
			establishedObs = nil
			torController.removeObserver(progressObs)
			progressObs = nil

			let response = await torController.info(forKeys: ["net/listeners/socks"])
			try checkGeneration(generation)

			guard let parts = response.first?.split(separator: ":"),
				  let host = parts.first,
				  let host = IPv4Address(String(host)),
				  let port = parts.last,
				  let port = Network.NWEndpoint.Port(String(port))
			else {
				throw Errors.noSocksAddr
			}

			guard self.torController === torController, host == .loopback, port.rawValue != 0 else { throw Errors.noSocksAddr }
			publishEndpoint(.hostPort(host: Network.NWEndpoint.Host.ipv4(host), port: port))
			PoWDiagnostics.shared.record("Tor SOCKS listener ready")
			setDiagnosticEvents(PoWDiagnostics.shared.enabled)
		}
		catch {
			if lifecycleGeneration == generation { stop() }

			throw error
		}
	}

	@MainActor
	func updateConfig(_ transport: Transport) async throws {
		self.transport = transport

		do {
			try startTransport()
		}
		catch {
			throw error
		}

		guard let torController = torController else {
			return
		}

		let resetKeys = ["UseBridges", "ClientTransportPlugin", "Bridge",
						 "EntryNodes", "ExitNodes", "ExcludeNodes", "StrictNodes"]

		do {
			for key in resetKeys {
				try await torController.resetConf(forKey: key)
			}
			try await torController.setConfs(transportConf(Transport.asConf))
		} catch {
			stop()
			throw error
		}
	}

	@MainActor
	func stop() {
		lifecycleGeneration &+= 1
		cancelBootstrap()
		torController?.removeObserver(diagnosticObs)
		diagnosticObs = nil
		diagnosticAdded.removeAll()
		PoWDiagnostics.shared.record("Tor stopped")
		retireEndpoint()
#if POW_LAB
		AppDelegate.shared?.allOpenTabs.forEach { $0.invalidateTorConnection() }
#endif

		torController?.removeObserver(self.establishedObs)
		torController?.removeObserver(self.progressObs)
		establishedObs = nil
		progressObs = nil

		torController?.disconnect()
		torController = nil

		torThread?.cancel()
		torThread = nil

		torConf = nil

		transport.stop()
	}

    func setDiagnosticEvents(_ enable: Bool) {
#if !POW_LAB
        guard let controller = torController, controller.isConnected, torSocks5 != nil else {
            if enable { PoWDiagnostics.shared.record("Built-in Tor not ready; will subscribe after bootstrap") }
            return
        }
        let existing = Set(controller.events.array.compactMap { $0 as? String })
        if enable {
            guard diagnosticObs == nil else { return }
            let wanted: Set<String> = ["HS_DESC", "CIRC", "STREAM", "INFO", "NOTICE", "WARN", "ERR"]
            diagnosticAdded = wanted.subtracting(existing)
            diagnosticObs = controller.addDiagnosticObserver { codes, lines, _ in
                guard codes.first?.intValue == 650,
                      let data = lines.first,
                      let line = String(data: data, encoding: .utf8) else { return false }
                PoWDiagnostics.shared.control(line)
                return false // Do not consume events needed by other observers.
            }
            controller.listenForDiagnosticEvents(Array(existing.union(wanted)).sorted()) { success, _ in
                PoWDiagnostics.shared.record(success ? "Tor diagnostic events subscribed" : "Tor diagnostic subscription failed")
            }
        } else {
            guard diagnosticObs != nil else { return }
            controller.removeObserver(diagnosticObs)
            diagnosticObs = nil
            controller.listenForDiagnosticEvents(Array(existing.subtracting(diagnosticAdded)).sorted()) { _, _ in }
            diagnosticAdded.removeAll()
        }
#endif
    }

    func getCircuits() async -> [TorCircuit] {
		await torController?.circuits() ?? []
	}

	func close(_ circuits: [TorCircuit]) async -> Bool {
		await torController?.close(circuits) ?? false
	}

	@discardableResult
	func close(_ ids: [String]) async -> Bool {
		await torController?.closeCircuits(byIds: ids) ?? false
	}

	func session(
		_ cookies: [HTTPCookie]? = nil, for url: URL? = nil,
		delegate: URLSessionDelegate? = nil, timeout: TimeInterval? = nil
	) throws -> URLSession
	{
		let conf = URLSessionConfiguration.ephemeral
		conf.waitsForConnectivity = true
		conf.allowsConstrainedNetworkAccess = true
		conf.allowsExpensiveNetworkAccess = true

		if let timeout {
			conf.timeoutIntervalForResource = timeout
		}

		if let cookies = cookies {
			conf.httpCookieStorage?.setCookies(cookies, for: url, mainDocumentURL: nil)
		}

#if POW_LAB
		guard #available(iOS 27.0, *) else { throw Errors.unsupportedOS }
		guard Settings.useBuiltInTor == true, status == .started else { throw Errors.noSocksAddr }
#endif
		proxyLock.lock()
		defer { proxyLock.unlock() }
		if Settings.useBuiltInTor == true {
			guard #available(iOS 17.0, *), let proxy = proxyEndpoint else { throw Errors.noSocksAddr }
			var configuration = ProxyConfiguration(socksv5Proxy: proxy)
			configuration.allowFailover = false
			conf.proxyConfigurations = [configuration]
		}
		let session = URLSession(configuration: conf, delegate: delegate, delegateQueue: .main)
		nativeSessions.removeAll { $0.value == nil }
		nativeSessions.append(WeakSession(session))
		return session
	}


	// MARK: Private Methods

	private func log(_ message: String) {
		Log.log(for: Self.self, message)
	}

	private func getTorConf() -> TorConfiguration {
		let conf = TorConfiguration()

		conf.ignoreMissingTorrc = true
		conf.cookieAuthentication = true
		conf.autoControlPort = true
		conf.clientOnly = true
		conf.avoidDiskWrites = true
		conf.dataDirectory = FileManager.default.torDir
		conf.clientAuthDirectory = FileManager.default.authDir

		// GeoIP files for circuit node country display.
		conf.geoipFile = Bundle.main.url(forResource: "geoip", withExtension: nil)
		conf.geoip6File = Bundle.main.url(forResource: "geoip6", withExtension: nil)

		var arguments = [String]()
		arguments.append(contentsOf: transportConf(Transport.asArguments).joined())
		arguments.append(contentsOf: ipStatus.torConf(transport, Transport.asArguments).joined())

		// Urgh. Transports and IP settings where ignored on first start.
		// Careful: `arguments as? NSMutableCopy == nil`
		conf.arguments.addObjects(from: arguments)

#if DEBUG
		let log = "notice stdout"
#else
		let log = "err file /dev/null"
#endif

		conf.options = [
			// Log
			"Log": log,
			"LogMessageDomains": "1",
			"SafeLogging": "1",

			// SOCKS5
			"SocksPort": "auto"]

		return conf
	}

	private func transportConf<T>(_ cv: (String, String) -> T) -> [T] {

		var arguments = transport.torConf(cv)

		if transport == .custom, let bridgeLines = Settings.customBridges {
			arguments += bridgeLines.map({ cv("Bridge", $0) })
		}

		arguments.append(cv("UseBridges", transport == .none ? "0" : "1"))

		return arguments
	}

	private func startTransport() throws {
		transport.stopAllOthers()

		try transport.start()
	}
}
