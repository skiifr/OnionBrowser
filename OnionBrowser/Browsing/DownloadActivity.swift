//
//  DownloadActivity.swift
//  OnionBrowser
//
//  Created by Benjamin Erhart on 19.05.23.
//  Copyright © 2023 Tigas Ventures, LLC (Mike Tigas)
//
//  This file is part of Onion Browser. See LICENSE file for redistribution terms.
//

import UIKit
import MBProgressHUD

class DownloadActivity: UIActivity, URLSessionDownloadDelegate {

	private var url: URL?


	private lazy var hud: MBProgressHUD = {
		let hud = MBProgressHUD()
		hud.mode = .annularDeterminate

		if let view = vc?.view {
			hud.add(to: view)
		}

		hud.button.setTitle(NSLocalizedString("Cancel", comment: ""))
		hud.button.addTarget(self, action: #selector(cancel), for: .touchUpInside)

		return hud
	}()

	private lazy var vc: BrowsingViewController? = {
		guard let url = url else {
			return nil
		}

		let context = getVcAndTab(for: url)

		tab = context?.tab

		return context?.vc
	}()

	private lazy var tab: Tab? = {
		guard let url = url else {
			return nil
		}

		let context = getVcAndTab(for: url)

		vc = context?.vc

		return context?.tab
	}()

	private var task: URLSessionDownloadTask?
	private var activeSession: URLSession?
	private var finished = false


	override var activityType: UIActivity.ActivityType? {
		return ActivityType(String(describing: type(of: self)))
	}

	override var activityTitle: String? {
		return NSLocalizedString("Download", comment: "")
	}

	override var activityImage: UIImage? {
		return UIImage(systemName: "square.and.arrow.down")
	}

	override func canPerform(withActivityItems activityItems: [Any]) -> Bool {
		guard activityItems.count == 1,
			  isGood(activityItems.first),
			  let url = activityItems.first as? URL,
			  let context = getVcAndTab(for: url),
			  !(context.tab.downloadedFile?.exists ?? false)
		else {
			return false
		}

		return true
	}

	override func prepare(withActivityItems activityItems: [Any]) {
		url = activityItems.first(where: { isGood($0) }) as? URL
	}

	override func perform() {
		guard let url = url,
			  let webView = tab?.webView
		else {
			return finishOnce(false)
		}

		hud.show(animated: true)

		webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
			guard let self, !self.finished else { return }
			guard webView === self.tab?.webView else { self.finishOnce(false); return }
			do {
				let session = try TorManager.shared.session(cookies, for: url, delegate: self)
				self.activeSession = session
				self.task = session.downloadTask(with: URLRequest(url: url))
				self.task?.resume()
			} catch {
				self.showError(error)
				self.finishOnce(false)
			}
		}
	}


	// MARK: URLSessionTaskDelegate

	func urlSession(_ session: URLSession, task: URLSessionTask,
					didReceive challenge: URLAuthenticationChallenge,
					completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void)
	{
		guard let tab = tab else {
			return completionHandler(.cancelAuthenticationChallenge, nil)
		}

		tab.handle(challenge: challenge, completionHandler)
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		guard !finished else { return }
		if let error { showError(error) }
		finishOnce(false)
	}


	// MARK: URLSessionDownloadDelegate

	func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
		guard !finished, OrbotManager.shared.allowRequests(), let response = downloadTask.response as? HTTPURLResponse,
			  response.statusCode >= 200 && response.statusCode < 300,
			  let filename = response.suggestedFilename,
			  let destination = DownloadHelper.destination(for: filename),
			  let vc = vc,
			  let actionBt = vc.actionBt
		else {
			showError(nil)

			return finishOnce(false)
		}

		do {
			try FileManager.default.moveItem(at: location, to: destination)
		}
		catch {
			DownloadHelper.discard(destination)
			showError(error)

			return finishOnce(false)
		}

		tab?.downloadedFile = destination

		hud.hide(animated: true)

		vc.action(actionBt)

		finishOnce(true)
	}

	func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
					didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
					totalBytesExpectedToWrite: Int64)
	{
		guard !finished, totalBytesExpectedToWrite > 0 else { return }
		hud.progress = min(1, Float(totalBytesWritten) / Float(totalBytesExpectedToWrite))
	}


	// MARK: Private Methods

	@objc
	private func cancel() {
		task?.cancel()
		hud.hide(animated: true)
		finishOnce(false)
	}

	private func finishOnce(_ success: Bool) {
		guard !finished else { return }
		finished = true
		if success { activeSession?.finishTasksAndInvalidate() }
		else { activeSession?.invalidateAndCancel() }
		activeSession = nil
		activityDidFinish(success)
	}

	private func isGood(_ value: Any?) -> Bool {
		guard let url = value as? URL,
			  !url.isSpecial,
			  // If this is a file URL, it is already downloaded and can be shared right away!
			  !url.isFileURL
		else {
			return false
		}

		return true
	}

	private func getVcAndTab(for url: URL) -> (vc: BrowsingViewController, tab: Tab)? {
		for vc in AppDelegate.shared?.browsingUis ?? [] {
			if let tab = vc.tabs.first(where: { $0.url == url }) {
				return (vc, tab)
			}
		}

		return nil
	}

	private func showError(_ error: Error?) {
		hud.mode = .customView
		hud.customView = UIImageView(image: UIImage(systemName: "exclamationmark.triangle"))

		if let error = error?.localizedDescription, !error.isEmpty {
			hud.label.text = error
		}

		hud.hide(animated: true, afterDelay: 3)
	}
}
