//
//  Log.swift
//  OnionBrowser
//
//  Created by Benjamin Erhart on 27.02.25.
//

import Foundation
import OSLog

#if POW_LAB
public class Log {
    static func error(for class: AnyClass, _ message: String) {}
    static func debug(for class: AnyClass, _ message: String) {}
    static func log(for class: AnyClass, level: OSLogType = .default, _ message: String) {}
}
final class PoWDiagnostics: @unchecked Sendable {
    static let shared = PoWDiagnostics()
    var enabled: Bool { false }
    func setEnabled(_ value: Bool) {}
    func clear() {}
    func record(_ event: String) {}
    func report() -> String { "" }
    func control(_ line: String) {}
    func browserError(_ error: Error, stage: String) {}
}
#else
public class Log {

	private static var loggers = [String: Logger]()


	static func error(for class: AnyClass, _ message: String) {
		logger(for: `class`)?
#if DEBUG
			.error("\(message, privacy: .public)")
#else
			.error("\(message)")
#endif
	}

	static func debug(for class: AnyClass, _ message: String) {
		logger(for: `class`)?
#if DEBUG
			.debug("\(message, privacy: .public)")
#else
			.debug("\(message)")
#endif
	}

	static func log(for class: AnyClass, level: OSLogType = .default, _ message: String) {
		logger(for: `class`)?
#if DEBUG
			.log(level: level, "\(message, privacy: .public)")
#else
			.log(level: level, "\(message)")
#endif
	}


	private static func logger(for class: AnyClass) -> Logger? {
		let id = String(describing: `class`)

		if loggers[id] == nil {
			loggers[id] = Logger(subsystem: Bundle(for: `class`).bundleIdentifier ?? id, category: id)
		}

		return loggers[id]
	}
}


// Opt-in, bounded, memory-only diagnostic events. Only fixed labels and
// allowlisted protocol values are retained; never raw URLs or control lines.
final class PoWDiagnostics: @unchecked Sendable {
    static let shared = PoWDiagnostics()
    private let lock = NSLock()
    private var active = false
    private var lines: [String] = []

    var enabled: Bool {
        lock.lock(); defer { lock.unlock() }
        return active
    }

    func setEnabled(_ value: Bool) {
        lock.lock()
        active = value
        if !value { lines.removeAll() }
        lock.unlock()
        if value { record("Capture started") }
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        lines.removeAll()
    }

    func record(_ event: String) {
        lock.lock(); defer { lock.unlock() }
        guard active else { return }
        lines.append("\(ISO8601DateFormatter().string(from: Date())) \(event)")
        if lines.count > 1200 { lines.removeFirst(lines.count - 1200) }
    }

    func report() -> String {
        lock.lock(); defer { lock.unlock() }
        return (["Onion PoW Lab | diagnostics",
                 "Capture: \(active ? "on" : "off")",
                 "Target build: C Tor 0.4.9.18; interpreted HashX configured",
                 "Sanitized events; no per-request circuit attribution.",
                 "PoW effort is shown if exposed by Tor, not solver duration.", ""] + lines).joined(separator: "\n")
    }

    private func allowed(_ value: String?, _ values: Set<String>) -> String {
        guard let value, values.contains(value) else { return "OTHER" }
        return value
    }

    func control(_ line: String) {
        guard enabled else { return }
        let p = line.split(separator: " ").map(String.init)
        guard let kind = p.first else { return }
        func field(_ key: String) -> String? {
            let prefix = key + "="
            return p.first(where: { $0.hasPrefix(prefix) }).map { String($0.dropFirst(prefix.count)) }
        }
        let reason = allowed(field("REASON"), ["NONE","TIMEOUT","CONNECTFAILED","DESTROYED","FINISHED","INTERNAL",
            "TORPROTOCOL","RESOURCELIMIT","NOPATH","NOSUCHSERVICE","REQUESTED","OR_CONN_CLOSED","NOT_FOUND",
            "QUERY_REJECTED","BAD_DESC","NO_HSDIR","UNEXPECTED","CANT_ATTACH","EXITPOLICY","RESOLVEFAILED","CONNRESET"])
        switch kind {
        case "HS_DESC":
            record("Tor descriptor \(allowed(p.dropFirst().first, ["REQUESTED","RECEIVED","FAILED","CREATED","IGNORE"])) reason=\(reason)")
        case "CIRC":
            let purpose = allowed(field("PURPOSE"), ["HS_CLIENT_INTRO","HS_CLIENT_REND"])
            let hs = allowed(field("HS_STATE"), ["HSCI_CONNECTING","HSCI_INTRO_SENT","HSCI_DONE","HSCR_CONNECTING",
                "HSCR_ESTABLISHED_IDLE","HSCR_ESTABLISHED_WAITING","HSCR_JOINED"])
            guard purpose != "OTHER" || hs != "OTHER" else { return }
            let state = allowed(p.count > 2 ? p[2] : nil, ["LAUNCHED","BUILT","EXTENDED","FAILED","CLOSED","GUARD_WAIT"])
            var effort = ""
            if let pow = field("HS_POW"), pow.hasPrefix("v1,"), let n = UInt32(pow.dropFirst(3)) {
                effort = " PoW v1 effort=\(n)"
            }
            record("Tor circuit \(state) purpose=\(purpose) hs=\(hs) reason=\(reason)\(effort)")
        case "STREAM":
            let state = allowed(p.count > 2 ? p[2] : nil, ["NEW","NEWRESOLVE","SENTCONNECT","SENTRESOLVE",
                "SUCCEEDED","FAILED","CLOSED","DETACHED","REMAP","CONTROLLER"])
            record("Tor stream \(state) reason=\(reason)")
        case "INFO","NOTICE","WARN","ERR":
            let s = line.lowercased()
            if s.contains("proof-of-work") || s.contains("proof of work") || s.contains("equix") || s.contains("hashx") {
                record("Tor \(kind) PoW-related message")
            } else if s.contains("rendezvous") {
                record("Tor \(kind) rendezvous-related message")
            } else if s.contains("introduction point") {
                record("Tor \(kind) introduction-related message")
            } else if s.contains("descriptor") {
                record("Tor \(kind) descriptor-related message")
            }
        default: break
        }
    }

    func browserError(_ error: Error, stage: String) {
        let e = error as NSError
        let domain = allowed(e.domain, [NSURLErrorDomain, NSOSStatusErrorDomain, NSCocoaErrorDomain,
                                        "WebKitErrorDomain","WKErrorDomain","NSPOSIXErrorDomain"])
        record("Web \(stage) error domain=\(domain) code=\(e.code)")
    }
}

#endif
