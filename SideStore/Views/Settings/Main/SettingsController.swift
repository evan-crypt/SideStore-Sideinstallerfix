//
//  SettingsController.swift
//  SideStore
//

#if os(iOS)
import Intents
import IntentsUI
import MessageUI
import SwiftUI
@preconcurrency import UIKit

@MainActor
final class SettingsRouter: NSObject {
    enum Screen: String {
        case appIcons, errorLog, licenses, refreshAttempts
    }

    weak var controller: UIViewController?

    func open(_ screen: Screen) {
        let next = UIStoryboard(name: "Settings", bundle: .main).instantiateViewController(withIdentifier: screen.rawValue)
        next.navigationItem.largeTitleDisplayMode = .never
        controller?.navigationController?.pushViewController(next, animated: true)
    }

    func open<Page: View>(_ page: Page, title: String? = nil) {
        let next = UIHostingController(rootView: page)
        next.title = title
        controller?.navigationController?.pushViewController(next, animated: true)
    }

    func openFolder(_ url: URL? = nil) {
        let pick: (URL) -> Void = { [weak self] in self?.openFolder($0) }
        if let url {
            open(DirectoryExplorerView(url: url, onSelectFolder: pick))
        } else {
            StorageExplorerView.clearCache()
            open(StorageExplorerView(onSelectFolder: pick))
        }
    }

    func openWeb(_ url: URL) {
        controller?.openWebURL(url, preferredTintColor: .altPrimary)
    }

    func toast(_ text: String, detail: String? = nil) {
        guard let controller else { return }
        ToastView(text: text, detailText: detail).show(in: controller)
    }

    func addToSiri() {
        guard let shortcut = INShortcut(intent: INInteraction.refreshAllApps().intent) else { return }
        let sheet = INUIAddVoiceShortcutViewController(shortcut: shortcut)
        sheet.delegate = self
        sheet.modalPresentationStyle = .formSheet
        controller?.present(sheet, animated: true)
    }

    func sendMail() {
        guard MFMailComposeViewController.canSendMail() else {
            toast(NSLocalizedString("Cannot Send Mail", comment: ""))
            return
        }
        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = self
        mail.setToRecipients(["support@sidestore.io"])
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        mail.setSubject("SideStore \(version) Feedback")
        controller?.present(mail, animated: true)
    }

    func signOut(then done: @escaping () -> Void) {
        let options = SignOutAlertViewController()
        let alert = UIAlertController(
            title: NSLocalizedString("Sign Out", comment: ""),
            message: NSLocalizedString("Are you sure you want to sign out? You will no longer be able to install or refresh apps once you sign out.", comment: ""),
            preferredStyle: .alert
        )
        alert.setValue(options, forKey: "contentViewController")
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Sign Out", comment: ""), style: .destructive) { _ in
            let certificate = options.isChecked
            let anisette = options.isKeepAnisetteChecked
            let anisetteHeaders = options.isKeepAnisetteHeadersChecked
            let signHeaders = options.isKeepSideSignHeadersChecked
            Task { @MainActor in
                await AuthManager.shared.signOut(keepCertificate: certificate, keepAnisetteData: anisette,
                                                 keepAnisetteHeaders: anisetteHeaders, keepSideSignHeaders: signHeaders)
                done()
            }
        })
        controller?.present(alert, animated: true)
    }

    func resetADI() {
        let options = ResetAdiAlertViewController()
        let alert = UIAlertController(
            title: NSLocalizedString("Reset adi.pb", comment: ""),
            message: NSLocalizedString("This signs you out of your Apple ID in SideStore and clears the saved Anisette data. Your signing certificate is kept.", comment: ""),
            preferredStyle: .alert
        )
        alert.setValue(options, forKey: "contentViewController")
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Reset & Sign Out", comment: ""), style: .destructive) { [weak self] _ in
            let keepHeaders = options.isKeepHeadersChecked
            Task { @MainActor in
                await AuthManager.shared.signOut(keepCertificate: true, keepAnisetteData: false, keepAnisetteHeaders: keepHeaders)
                self?.toast(NSLocalizedString("Cleared adi.pb!", comment: ""),
                            detail: NSLocalizedString("Sign in again to finish.", comment: ""))
            }
        })
        controller?.present(alert, animated: true)
    }
}

extension SettingsRouter: @preconcurrency MFMailComposeViewControllerDelegate {
    func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
        controller.dismiss(animated: true)
        if let error { toast(error.localizedDescription) }
    }
}

extension SettingsRouter: @preconcurrency INUIAddVoiceShortcutViewControllerDelegate {
    func addVoiceShortcutViewController(_ controller: INUIAddVoiceShortcutViewController, didFinishWith voiceShortcut: INVoiceShortcut?, error: Error?) {
        controller.dismiss(animated: true)
        if let error { toast(error.localizedDescription) }
    }

    func addVoiceShortcutViewControllerDidCancel(_ controller: INUIAddVoiceShortcutViewController) {
        controller.dismiss(animated: true)
    }
}

final class SettingsController: UIHostingController<SettingsHomeView> {
    private let router = SettingsRouter()

    init() {
        super.init(rootView: SettingsHomeView(router: router))
        router.controller = self
        title = NSLocalizedString("Settings", comment: "")
        navigationItem.largeTitleDisplayMode = .always
        NotificationCenter.default.addObserver(self, selector: #selector(openErrorLog), name: ToastView.openErrorLogNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    @objc private func openErrorLog() {
        guard !(navigationController?.topViewController is ErrorLogViewController) else { return }
        navigationController?.popToRootViewController(animated: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.router.open(.errorLog) }
    }
}
#endif
