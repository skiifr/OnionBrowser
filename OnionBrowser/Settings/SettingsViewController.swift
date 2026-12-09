//
//  SettingsViewController.swift
//  OnionBrowser2
//
//  Created by Benjamin Erhart on 09.10.19.
//  Copyright © 2012 - 2023, Tigas Ventures, LLC (Mike Tigas)
//
//  This file is part of Onion Browser. See LICENSE file for redistribution terms.
//

import UIKit
import Eureka
import OrbotKit

class SettingsViewController: FixedFormViewController {

	private var updatingAppLock = false

	private let defaultSecurityRow = LabelRow() {
		$0.title = NSLocalizedString("Default Security", comment: "Option title")
		$0.cell.textLabel?.numberOfLines = 0
		$0.cell.accessoryType = .disclosureIndicator
		$0.cell.selectionStyle = .default
	}

	private let searchEngineRow = LabelRow() {
		$0.title = NSLocalizedString("Search Engine", comment: "Option title")
		$0.value = Settings.searchEngine.name
		$0.cell.textLabel?.numberOfLines = 0
		$0.cell.accessoryType = .disclosureIndicator
		$0.cell.selectionStyle = .default
	}


	@objc
	class func instantiate() -> UINavigationController {
		return UINavigationController(rootViewController: self.init())
	}

	override func viewDidLoad() {
		super.viewDidLoad()

		navigationItem.leftBarButtonItem = UIBarButtonItem(
			barButtonSystemItem: .done, target: self, action: #selector(dismsiss_))
		navigationItem.title = NSLocalizedString("Settings", comment: "Scene title")

#if !POW_LAB
		if Settings.useBuiltInTor == true {
			form
			+++ ButtonRow {
				$0.title = String(format: NSLocalizedString("Switch back to %@", comment: "Placeholder is 'Orbot'"), OrbotKit.orbotName)
			}
			.onCellSelection { [weak self] _, _ in
				TorManager.shared.stop()

				AppDelegate.shared?.allOpenTabs.forEach({ $0.reinitWebView() })

				Settings.useBuiltInTor = false

				Task {
					await self?.view.sceneDelegate?.show(await OrbotManager.shared.checkStatus())
				}
			}
		}
#endif

		form
		+++ defaultSecurityRow
		.onCellSelection { [weak self] _, _ in
			self?.showDefaultSecurity()
		}

		+++ Section(header: NSLocalizedString("Search", comment: "Section header"),
					footer: NSLocalizedString("Choose your search engine. Automatic search suggestions are disabled in the privacy build.", comment: "Explanation in section footer"))

		<<< searchEngineRow
		.onCellSelection { [weak self] _, _ in
			self?.navigationController?.pushViewController(SearchEnginesViewController(), animated: true)
		}

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Auto-Complete Search Results", comment: "Option title")
			$0.value = Settings.searchLive
#if POW_LAB
            $0.disabled = true
            $0.title = "Auto-complete disabled for privacy"
#endif
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { row in
			if let value = row.value {
				Settings.searchLive = value
			}
		}

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Stop Auto-Complete at First Dot", comment: "Option title")
			$0.value = Settings.searchLiveStopDot
#if POW_LAB
            $0.disabled = true
#endif
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { row in
			if let value = row.value {
				Settings.searchLiveStopDot = value
			}
		}

		+++ Section(header: NSLocalizedString("Privacy & Security", comment: "Section header"),
					footer: NSLocalizedString("Choose how long app remembers open tabs.", comment: "Explanation in section footer"))

		<<< LabelRow() {
			$0.title = NSLocalizedString("Custom Site Security", comment: "Option label")
			$0.cell.textLabel?.numberOfLines = 0
			$0.cell.accessoryType = .disclosureIndicator
			$0.cell.selectionStyle = .default
		}
		.onCellSelection { [weak self] _, _ in
			self?.navigationController?.pushViewController(CustomSitesViewController(), animated: true)
		}

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Tell websites that you object to processing and selling of your personal data", comment: "Option title")
			$0.value = Settings.sendGpc
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { row in
			if let value = row.value {
				Settings.sendGpc = value
			}
		}

		<<< LabelRow() {
			$0.title = NSLocalizedString("Cookies and Local Storage", comment: "Option title")
			$0.cell.textLabel?.numberOfLines = 0
			$0.cell.accessoryType = .disclosureIndicator
			$0.cell.selectionStyle = .default
		}
		.onCellSelection { [weak self] _, _ in
			self?.navigationController?.pushViewController(
				Storage1ViewController(), animated: true)
		}

		<<< SwitchRow() {
			switch SecureEnclave.biometryType() {
			case .touchID:
				$0.title = NSLocalizedString("Lock App with Touch ID or Device Passcode", comment: "")

			case .faceID:
				$0.title = NSLocalizedString("Lock App with Face ID or Device Passcode", comment: "")

			default:
				$0.title = NSLocalizedString("Lock App with Device Passcode", comment: "")
			}

			$0.value = SecureEnclave.loadKey() != nil
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { [weak self] row in
            guard let self, !self.updatingAppLock else { return }
            self.updatingAppLock = true
            defer { self.updatingAppLock = false }
			let newValue: Bool

			if row.value ?? false {
				newValue = SecureEnclave.createKey() != nil
			}
			else {
				newValue = !SecureEnclave.removeKey()
			}

			// Seems, we can't create a key. Maybe running on a simulator?
			if newValue != row.value {
				// Keep the form delegate installed; only suppress our own callback.
				row.value = newValue
				row.updateCell()
			}
		}

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Hide App Content when in Background", comment: "")
			$0.value = Settings.hideContent
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange({ row in
			Settings.hideContent = row.value ?? false
		})

		<<< PushRow<TabSecurityLevel>() {
			$0.title = NSLocalizedString("Tab Security", comment: "Option title")
			$0.selectorTitle = $0.title
			$0.options = [TabSecurityLevel.alwaysRemember,
						  TabSecurityLevel.forgetOnShutdown,
						  TabSecurityLevel.clearOnBackground]

			$0.value = Settings.tabSecurity

			$0.cell.textLabel?.numberOfLines = 0
		}
		.onPresent { vc, selectorVc in
			// This is just to trigger the usage of #sectionFooterTitleForKey
			selectorVc.sectionKeyForValue = { value in
				return NSLocalizedString("Tab Security", comment: "Option title")
			}

			selectorVc.sectionFooterTitleForKey = { key in
				return NSLocalizedString("Choose how long app remembers open tabs.", comment: "")
			}
		}
		.onChange { row in
			if let value = row.value {
				Settings.tabSecurity = value
			}
		}

		+++ Section(header: NSLocalizedString("Miscellaneous", comment: "Section header"),
					footer: NSLocalizedString("Changing this option requires restarting the app.",
											  comment: "Option explanation"))

		<<< LabelRow() {
			$0.title = NSLocalizedString("URL Blocker", comment: "Option label")
			$0.cell.textLabel?.numberOfLines = 0
			$0.cell.accessoryType = .disclosureIndicator
			$0.cell.selectionStyle = .default
		}
		.onCellSelection { [weak self] _, _ in
			self?.navigationController?.pushViewController(BlocklistViewController(), animated: true)
		}

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Mute Audio with Mute Switch", comment: "Option title")
			$0.value = Settings.muteWithSwitch
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { row in
			if let value = row.value {
				Settings.muteWithSwitch = value
			}
		}

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Disable Bookmarks on Start Page", comment: "Option title")
			$0.value = Settings.disableBookmarksOnStartPage
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange({ row in
			if let value = row.value, value != Settings.disableBookmarksOnStartPage {
				Settings.disableBookmarksOnStartPage = value

				NcBookmarks.updateStartPage(force: true)

				for tab in AppDelegate.shared?.allOpenTabs ?? [] {
					if tab.url == URL.start {
						tab.refresh()
					}
				}
			}
		})

		<<< SwitchRow() {
			$0.title = NSLocalizedString("Allow 3rd-Party Keyboards", comment: "Option title")
			$0.value = Settings.thirdPartyKeyboards
			$0.cell.switchControl.onTintColor = .accent
			$0.cell.textLabel?.numberOfLines = 0
		}
		.onChange { row in
			if let value = row.value {
				Settings.thirdPartyKeyboards = value
			}
		}


#if !POW_LAB
        form
        +++ Section(header: "PoW Lab", footer: "Opt-in, sanitized connection diagnostics.")
        <<< LabelRow() {
            $0.title = "Diagnostics / Debug Mode"
            $0.cell.accessoryType = .disclosureIndicator
            $0.cell.selectionStyle = .default
        }
        .onCellSelection { [weak self] _, _ in
            self?.navigationController?.pushViewController(PoWDiagnosticsViewController(), animated: true)
        }

#endif
        let section = Section(header: NSLocalizedString("Support", comment: "Section header"),
							  footer: String(
								format: NSLocalizedString("Version %@", comment: "Version info at end of scene"),
								Bundle.main.version))

		form
		+++ section
		<<< ButtonRow() {
			$0.title = NSLocalizedString("Report a Bug", comment: "Button title")
			$0.cell.textLabel?.numberOfLines = 0
		}
		.cellUpdate { cell, _ in
			cell.textLabel?.textAlignment = .natural
		}
		.onCellSelection { [weak self] _, _ in
			self?.view.sceneDelegate?.browsingUi.addNewTab(
				URL(string: "https://github.com/OnionBrowser/OnionBrowser/issues"),
				transition: .notAnimated)

			self?.dismsiss_()
		}

#if !POW_LAB
		if let url = URL(string: "itms-apps://itunes.apple.com/app/id519296448"),
			UIApplication.shared.canOpenURL(url) {

			section
			<<< ButtonRow() {
				$0.title = NSLocalizedString("Rate on App Store", comment: "Button title")
				$0.cell.textLabel?.numberOfLines = 0
			}
			.cellUpdate { cell, _ in
				cell.textLabel?.textAlignment = .natural
			}
			.onCellSelection { _, _ in
				UIApplication.shared.open(url, options: [:])
			}
		}
#endif

		section
		<<< LabelRow() {
			$0.title = NSLocalizedString("Fund Development", comment: "Button title")
			$0.cell.textLabel?.numberOfLines = 0
			$0.cell.accessoryType = .disclosureIndicator
			$0.cell.selectionStyle = .default
		}
		.onCellSelection { [weak self] _, _ in
			self?.navigationController?.pushViewController(DonationViewController(), animated: true)
		}

		<<< ButtonRow() {
			$0.title = NSLocalizedString("About", comment: "Button title")
			$0.cell.textLabel?.numberOfLines = 0
		}
		.cellUpdate { cell, _ in
			cell.textLabel?.textAlignment = .natural
		}
		.onCellSelection { [weak self] _, _ in
			self?.view.sceneDelegate?.browsingUi.addNewTab(
				URL.aboutOnionBrowser, transition: .notAnimated)

			self?.dismsiss_()
		}
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)

		defaultSecurityRow.value = SecurityPreset(HostSettings.forDefault()).description
		defaultSecurityRow.updateCell()

		searchEngineRow.value = Settings.searchEngine.name
		searchEngineRow.updateCell()
	}


	func showDefaultSecurity() {
		AppDelegate.shared?.dismissModals(of: SecurityViewController.self)

		navigationController?.pushViewController(
			SecurityViewController(), animated: true)
	}

	@objc private func dismsiss_() {
		navigationController?.dismiss(animated: true)
	}
}


final class PoWDiagnosticsViewController: UIViewController {
    private let toggle = UISwitch()
    private let console = UITextView()
    private var timer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Diagnostics"
        view.backgroundColor = .systemBackground
        let label = UILabel()
        label.text = "Debug capture"
        toggle.isOn = PoWDiagnostics.shared.enabled
        toggle.addTarget(self, action: #selector(changeCapture), for: .valueChanged)
        let row = UIStackView(arrangedSubviews: [label, UIView(), toggle])
        row.alignment = .center
        let note = UILabel()
        note.text = "Built-in Tor only. Enable capture, reproduce the problem, then return here. Turning off capture clears logs. Review before sharing."
        note.numberOfLines = 0
        note.font = .preferredFont(forTextStyle: .footnote)
        note.textColor = .secondaryLabel
        console.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        console.isEditable = false
        console.backgroundColor = .secondarySystemBackground
        console.layer.cornerRadius = 8
        let copy = UIButton(type: .system)
        copy.setTitle("Copy logs", for: .normal)
        copy.addTarget(self, action: #selector(copyLogs), for: .touchUpInside)
        let share = UIButton(type: .system)
        share.setTitle("Export", for: .normal)
        share.addTarget(self, action: #selector(shareLogs(_:)), for: .touchUpInside)
        let clear = UIButton(type: .system)
        clear.setTitle("Clear", for: .normal)
        clear.addTarget(self, action: #selector(clearLogs), for: .touchUpInside)
        let buttons = UIStackView(arrangedSubviews: [copy, share, clear])
        buttons.distribution = .fillEqually
        let stack = UIStackView(arrangedSubviews: [row, note, console, buttons])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            console.heightAnchor.constraint(greaterThanOrEqualToConstant: 100)
        ])
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        toggle.isOn = PoWDiagnostics.shared.enabled
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    @objc private func changeCapture() {
        PoWDiagnostics.shared.setEnabled(toggle.isOn)
        TorManager.shared.setDiagnosticEvents(toggle.isOn)
        refresh()
    }

    private func refresh() {
        let report = PoWDiagnostics.shared.report()
        if console.text != report {
            console.text = report
            console.scrollRangeToVisible(NSRange(location: (report as NSString).length, length: 0))
        }
    }

    @objc private func copyLogs() {
        UIPasteboard.general.setItems([["public.utf8-plain-text": PoWDiagnostics.shared.report()]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
        let alert = UIAlertController(title: "Copied", message: "Local clipboard expires in five minutes.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    @objc private func shareLogs(_ sender: UIButton) {
        let vc = UIActivityViewController(activityItems: [PoWDiagnostics.shared.report()], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = sender
        vc.popoverPresentationController?.sourceRect = sender.bounds
        present(vc, animated: true)
    }

    @objc private func clearLogs() {
        PoWDiagnostics.shared.clear()
        refresh()
    }
}
