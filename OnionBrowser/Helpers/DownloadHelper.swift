//
//  DownloadHelper.swift
//  OnionBrowser
//
//  Created by Benjamin Erhart on 28.07.22.
//  Copyright © 2012 - 2023, Tigas Ventures, LLC (Mike Tigas)
//
//  This file is part of Onion Browser. See LICENSE file for redistribution terms.
//


import Foundation

class DownloadHelper {

	private static let directory = FileManager.default.temporaryDirectory
		.appendingPathComponent("downloads", isDirectory: true)


	class func getDirectory() -> URL? {
		// Create directory, if it doesn't exist.
		if !directory.exists {
			do {
				try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
			}
			catch {
				Log.error(for: Self.self, "#getDirectory error=\(error)")

				return nil
			}
		}

		return directory
	}

	// Never treat a server-supplied name as a path; give each transfer a private directory.
	class func destination(for suggestedName: String) -> URL? {
		guard let root = getDirectory() else { return nil }
		let name = (suggestedName as NSString).lastPathComponent
		let safeName = name.isEmpty || name == "." || name == ".." || name.contains("\\") || name.contains("/") ? "download" : String(name.prefix(180))
		let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
		do {
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
				attributes: [.posixPermissions: NSNumber(value: 0o700)])
			return folder.appendingPathComponent(safeName, isDirectory: false)
		} catch { return nil }
	}

	class func discard(_ file: URL) {
		let parent = file.deletingLastPathComponent().standardizedFileURL
		let root = directory.standardizedFileURL
		if parent.deletingLastPathComponent() == root, UUID(uuidString: parent.lastPathComponent) != nil {
			try? FileManager.default.removeItem(at: parent)
		} else if parent == root {
			try? FileManager.default.removeItem(at: file)
		}
	}

	class func purge() {
		try? FileManager.default.removeItem(at: directory)
	}
}
