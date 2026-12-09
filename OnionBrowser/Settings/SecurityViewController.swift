//
//  SecurityViewController.swift
//  OnionBrowser2
//
//  Created by Benjamin Erhart on 16.10.19.
//  Copyright © 2012 - 2023, Tigas Ventures, LLC (Mike Tigas)
//
//  This file is part of Onion Browser. See LICENSE file for redistribution terms.
//

import UIKit
import Eureka
import SDCAlertView

class SecurityViewController: FixedFormViewController {

	var host: String?


	private static let uaStrings: [String: String] = {
        guard let path = Bundle.main.path(forResource: "ua-strings", ofType: "plist") else { return [:] }
        return NSDictionary(contentsOfFile: path) as? [String: String] ?? [:]
    }()

    private var syncingSecurityRows = false
    private var confirmingSecurityChange = false


	private lazy var hostSettings = host?.isEmpty ?? true
		? HostSettings.forDefault()
		: HostSettings.for(host)

	private let securityPresetsRow = SecurityPresetsRow()

	private let javaScriptRow = SwitchRow() {
		$0.title = NSLocalizedString("Allow JavaScript", comment: "Option title")
		$0.cell.switchControl.onTintColor = .accent
		$0.cell.textLabel?.numberOfLines = 0
	}

	private let lockdownModeRow = SwitchRow() {
		$0.title = NSLocalizedString("Lockdown Mode", comment: "Option title")
#if POW_LAB
        $0.title = "WebKit Lockdown Mode (system restrictions still apply)"
#endif
		$0.cell.switchControl.onTintColor = .accent
		$0.cell.textLabel?.numberOfLines = 0
	}

	private let orientationAndMotionRow = SwitchRow() {
		$0.title = NSLocalizedString("Allow Access to Orientation and Motion Data", comment: "Option title")
		$0.cell.switchControl.onTintColor = .accent
		$0.cell.textLabel?.numberOfLines = 0
	}

	private let mediaCaptureRow = SwitchRow() {
		$0.title = NSLocalizedString("Allow Access to Microphone and Video", comment: "Option title")
		$0.cell.switchControl.onTintColor = .accent
		$0.cell.textLabel?.numberOfLines = 0
	}


	override func viewDidLoad() {
		super.viewDidLoad()

		navigationItem.title = host ?? NSLocalizedString("Default Security", comment: "Scene title")

		// We're the root here! Provide a means to exit.
		if navigationController?.viewControllers.first == self {
			navigationItem.leftBarButtonItem = UIBarButtonItem(
				barButtonSystemItem: .done, target: self,
				action: #selector(_dismiss))
		}

		securityPresetsRow.value = SecurityPreset(hostSettings)

		javaScriptRow.value = hostSettings.javaScript
		lockdownModeRow.value = hostSettings.lockdownMode
		orientationAndMotionRow.value = hostSettings.orientationAndMotion
		mediaCaptureRow.value = hostSettings.mediaCapture

		// We need to hide the lockdown mode setting here. If we try to do it inline
		// below, there's a weird bug, were row.section?.host == nil which makes the
		// onChange callback not fire. Super strange.
		if #available(iOS 16.0, *) {
			// All good
		}
		else {
			lockdownModeRow.hidden = true
		}


		form
		+++ (host != nil ? Section() : Section("to be replaced in #willDisplayHeaderView to avoid capitalization"))

		<<< securityPresetsRow
		.onChange { [weak self] row in
            guard let self, !self.syncingSecurityRows,
                  let values = row.value?.values else { return }
            guard !self.confirmingSecurityChange else {
                self.syncSecurityRows()
                return
            }
            self.applySecurity(values.javaScript, values.lockdownMode,
                               values.orientationAndMotion, values.mediaCapture)
        }

		+++ javaScriptRow
		.onChange { [weak self] row in
			guard let self, !self.syncingSecurityRows else {
				return
			}

			self.alertBeforeChange(
				row.value ?? false,
				self.hostSettings.lockdownMode,
				self.hostSettings.orientationAndMotion,
				self.hostSettings.mediaCapture)
		}

		<<< lockdownModeRow
		.onChange { [weak self] row in
			guard let self, !self.syncingSecurityRows else {
				return
			}

			self.alertBeforeChange(
				self.hostSettings.javaScript,
				row.value ?? false,
				self.hostSettings.orientationAndMotion,
				self.hostSettings.mediaCapture)
		}

		<<< orientationAndMotionRow
		.onChange { [weak self] row in
			guard let self, !self.syncingSecurityRows else {
				return
			}

			self.alertBeforeChange(
				self.hostSettings.javaScript,
				self.hostSettings.lockdownMode,
				row.value ?? false,
				self.hostSettings.mediaCapture)
		}

		<<< mediaCaptureRow
		.onChange { [weak self] row in
			guard let self, !self.syncingSecurityRows else {
				return
			}

			self.alertBeforeChange(
				self.hostSettings.javaScript,
				self.hostSettings.lockdownMode,
				self.hostSettings.orientationAndMotion,
				row.value ?? false)
		}

		+++ Section(footer: NSLocalizedString("Handle tapping on links in a non-standard way to avoid possibly opening external applications.",
											  comment: "Option description"))

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Block Insecure HTTP Requests", comment: "Option title")
			$0.value = hostSettings.blockInsecureHttp
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { [weak self] row in
			self?.hostSettings.blockInsecureHttp = row.value ?? false
		}

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Allow Link Preview", comment: "Option title")
			$0.value = hostSettings.linkPreview
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange({ [weak self] row in
			self?.hostSettings.linkPreview = row.value ?? false
		})

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Universal Link Protection", comment: "Option title")
			$0.value = hostSettings.universalLinkProtection
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { [weak self] row in
			self?.hostSettings.universalLinkProtection = row.value ?? false
		}

		+++ Section(header: NSLocalizedString("Privacy", comment: "Section title"),
					footer: NSLocalizedString("Allow hosts to permanently store cookies and local storage databases.", comment: "Option description"))

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Allow Persistent Cookies", comment: "Option title")
			$0.value = hostSettings.whitelistCookies
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { [weak self] row in
			self?.hostSettings.whitelistCookies = row.value ?? false
		}

		let section = Section(header: NSLocalizedString("Other", comment: "Section title"),
							  footer: NSLocalizedString("Custom user-agent string, or blank to use the default.",
														comment: "Option description"))

		form
		+++ section

		if hostSettings.ignoreTlsErrors {
			section
			<<< SwitchRow() {
				$0.title = NSLocalizedString("Ignore TLS Errors", comment: "Option title")
				$0.value = hostSettings.ignoreTlsErrors
				$0.cell.switchControl.onTintColor = .accent
				$0.cell.textLabel?.numberOfLines = 0
			}
			.onChange { [weak self] row in
				self?.hostSettings.ignoreTlsErrors = false

				row.cell.switchControl.isEnabled = false
			}
		}

		section
		<<< SwitchRow() {
			$0.title = NSLocalizedString("Follow Onion-Location Header Automatically", comment: "")
			$0.value = hostSettings.followOnionLocationHeader
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { [weak self] row in
			self?.hostSettings.followOnionLocationHeader = row.value ?? false
		}

		let uaRow = TextRow() {
			$0.title = NSLocalizedString("User Agent", comment: "Option title")
			$0.value = hostSettings.userAgent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.cellUpdate { cell, _ in
			cell.textField.clearButtonMode = .whileEditing
		}
		.onChange { [weak self] row in
			self?.hostSettings.userAgent = row.value ?? ""
		}

		section
		<<< uaRow

		if !SecurityViewController.uaStrings.isEmpty {
			let section = Section(
				header: NSLocalizedString("Popular User Agents", comment: ""),
				footer: NSLocalizedString("These might change server behaviour. E.g. show or not show Captchas or return pages meant for desktop browsers.", comment: ""))

			form
			+++ section

			for key in SecurityViewController.uaStrings.keys.sorted() {
				section
				<<< ButtonRow() {
					$0.title = key
					$0.value = SecurityViewController.uaStrings[key]
				}
				.onCellSelection({ _, row in
					uaRow.value = row.value
					uaRow.updateCell()
				})
			}
		}
}

	override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)

		hostSettings.save().store()
	}


	// MARK: UITableViewDelegate

	/**
	Workaround to avoid capitalization of header.
	*/
	func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
		if section == 0,
			let header = view as? UITableViewHeaderFooterView {

			header.textLabel?.text = String(format:
				NSLocalizedString("This is your default security setting for every website you visit in %@.",
								  comment: "Scene description, placeholder will contain app name"),
											Bundle.main.displayName)
		}
	}


	// MARK: Private Methods

	@objc
	private func _dismiss() {
		dismiss(animated: true)
	}

    // Updating the model and its controls is one transaction. Eureka's
    // programmatic value setters invoke onChange, so suppress re-entry.
    private func syncSecurityRows() {
        syncingSecurityRows = true
        defer { syncingSecurityRows = false }
        javaScriptRow.value = hostSettings.javaScript
        lockdownModeRow.value = hostSettings.lockdownMode
        orientationAndMotionRow.value = hostSettings.orientationAndMotion
        mediaCaptureRow.value = hostSettings.mediaCapture
        securityPresetsRow.value = SecurityPreset(hostSettings)
        javaScriptRow.updateCell()
        lockdownModeRow.updateCell()
        orientationAndMotionRow.updateCell()
        mediaCaptureRow.updateCell()
        securityPresetsRow.updateCell()
    }

    private func applySecurity(_ javaScript: Bool, _ lockdownMode: Bool,
                               _ orientationAndMotion: Bool, _ mediaCapture: Bool) {
        hostSettings.javaScript = javaScript
        hostSettings.lockdownMode = lockdownMode
        hostSettings.orientationAndMotion = orientationAndMotion
        hostSettings.mediaCapture = mediaCapture
        syncSecurityRows()
    }

    private func alertBeforeChange(_ javaScript: Bool, _ lockdownMode: Bool,
                                   _ orientationAndMotion: Bool, _ mediaCapture: Bool) {
        guard !syncingSecurityRows else { return }
        guard !confirmingSecurityChange else {
            syncSecurityRows()
            return
        }

        let preset = SecurityPreset(javaScript, lockdownMode, orientationAndMotion, mediaCapture)
        guard preset == .custom && SecurityPreset(hostSettings) != .custom else {
            applySecurity(javaScript, lockdownMode, orientationAndMotion, mediaCapture)
            return
        }

        // Restore the committed state until the user explicitly confirms.
        syncSecurityRows()
        guard presentedViewController == nil, view.window != nil else { return }
        confirmingSecurityChange = true
        let alert = UIAlertController(
            title: NSLocalizedString("Custom", comment: "Security level"),
            message: NSLocalizedString("By editing this setting, you have created a custom security setting.", comment: ""),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel) { [weak self] _ in
            self?.confirmingSecurityChange = false
            self?.syncSecurityRows()
        })
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default) { [weak self] _ in
            guard let self else { return }
            self.confirmingSecurityChange = false
            self.applySecurity(javaScript, lockdownMode, orientationAndMotion, mediaCapture)
        })
        present(alert, animated: true)
    }
}
