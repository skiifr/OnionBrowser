//
//  Tab+Downloads.swift
//  OnionBrowser2
//
//  Created by Benjamin Erhart on 22.11.19.
//  Copyright © 2012 - 2023, Tigas Ventures, LLC (Mike Tigas)
//
//  This file is part of Onion Browser. See LICENSE file for redistribution terms.
//

import Foundation
import QuickLook
@preconcurrency import WebKit

extension Tab: WKDownloadDelegate, QLPreviewControllerDelegate, QLPreviewControllerDataSource {

	func cancelDownload() {
		let download = activeDownload
		let file = downloadedFile
		activeDownload = nil
		downloadedFile = nil
		if let controller = previewController {
			controller.delegate = nil
			controller.dataSource = nil
			controller.willMove(toParent: nil)
			controller.view.removeFromSuperview()
			controller.removeFromParent()
			previewController = nil
		}
		if let download {
			download.delegate = nil
			download.cancel { _ in
				if let file { DownloadHelper.discard(file) }
			}
		} else if let file {
			DownloadHelper.discard(file)
		}
		overlay.removeFromSuperview()
	}

	func beginDownload(_ download: WKDownload, from source: WKWebView) {
		guard source === webView, OrbotManager.shared.allowRequests() else { download.cancel(nil); return }
		cancelDownload()
		activeDownload = download
		download.delegate = self
	}

	func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
				  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void)
	{
		guard download === activeDownload, OrbotManager.shared.allowRequests(),
			  let destination = DownloadHelper.destination(for: suggestedFilename) else {
			completionHandler(nil)
			return
		}
		downloadedFile = destination
		completionHandler(destination)
	}

	func download(_ download: WKDownload, didReceive challenge: URLAuthenticationChallenge,
				  completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void)
	{
		guard download === activeDownload, OrbotManager.shared.allowRequests() else {
			return completionHandler(.cancelAuthenticationChallenge, nil)
		}
		handle(challenge: challenge, completionHandler)
	}

	func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
		guard download === activeDownload else { return }
		activeDownload = nil
		cancelDownload()
		Log.error(for: Self.self, error.localizedDescription)
	}

	func downloadDidFinish(_ download: WKDownload) {
		guard download === activeDownload else { return }
		activeDownload = nil
		guard OrbotManager.shared.allowRequests(), downloadedFile?.exists == true else {
			cancelDownload()
			return
		}
		showDownload()
	}

	func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
		guard controller === previewController, let file = downloadedFile else {
			return URL(fileURLWithPath: "/dev/null") as NSURL
		}
		return file as NSURL
	}

	func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
		return controller === previewController && downloadedFile != nil ? 1 : 0
	}

	private func showDownload() {
		guard let parent = sceneDelegate?.browsingUi, downloadedFile?.exists == true else { return }
		let controller = QLPreviewController()
		previewController = controller
		controller.delegate = self
		controller.dataSource = self
		parent.addChild(controller)
		controller.view.add(to: self)
		controller.didMove(toParent: parent)
		if let scrollView = scrollView {
			scrollView.delegate?.scrollViewDidScrollToTop?(scrollView)
		}
	}
}
