//
//  SettingsHomeView.swift
//  SideStore
//

#if os(iOS)
import SideSign
import SwiftUI

@MainActor
final class AccountModel: ObservableObject {
    @Published var team: ALTTeam?
    @Published var email: String?
    @Published var status: AccountVerificationRow.Status = .completed
    @Published var isBusy = false

    func load() async {
        let found = AuthManager.shared.isAuthenticated ? try? await AuthManager.shared.getAuthenticatedTeam() : nil
        team = found
        email = AuthManager.shared.currentAppleID
        guard let found else {
            status = .completed
            return
        }
        if !UserDefaults.standard.isDeviceRegistered { status = .checking }
        let result = await AccountVerificationRow.verifyStatus(for: found)
        if !Task.isCancelled { status = result }
    }

    func signIn(from router: SettingsRouter) async {
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await AuthManager.shared.signIn(presentingViewController: router.controller)
        } catch is CancellationError {
        } catch {
            if let controller = router.controller { ToastView(error: error).show(in: controller) }
        }
        await load()
    }

    func finish(from router: SettingsRouter) async {
        guard let team, let controller = router.controller else { return }
        await AccountVerificationRow.resolvePendingActions(for: status, team: team, presentingViewController: controller)
        await load()
    }
}

struct SettingsHomeView: View {
    let router: SettingsRouter

    @StateObject private var account = AccountModel()
    @ObservedObject private var connection = ConnectionConfig.shared
    @ObservedObject private var theme = ThemeStyle.shared
    @State private var copied = false

    init(router: SettingsRouter) {
        self.router = router
    }

    var body: some View {
        ZStack {
            SideStoreBackground()
            ScrollView {
                VStack(spacing: 24) {
                    accountCard
                    deviceCard
                    appsCard
                    lookCard
                    helpCard
                    moreCard
                    versionButton
                }
                .padding(16)
                .padding(.bottom, 24)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .task { await account.load() }
    }

    @ViewBuilder
    private var accountCard: some View {
        if let team = account.team {
            SettingsCard {
                HStack(spacing: 14) {
                    Text(String(team.name.prefix(1)).uppercased())
                        .font(.title2.weight(.bold))
                        .foregroundColor(.white)
                        .frame(width: 54, height: 54)
                        .background(LinearGradient(colors: [.sideStorePrimary, theme.secondary], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(team.name).font(.headline)
                        if let email = account.email {
                            Text(email).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                        }
                        Text(team.type.localizedDescription).font(.caption).foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                statusRow
                SettingsLink(NSLocalizedString("Switch Apple ID", comment: ""), icon: "person.2.fill", tint: .blue) { AccountsView() }
                SettingsButton(NSLocalizedString("Sign Out", comment: ""), icon: "rectangle.portrait.and.arrow.right", tint: .red, isRed: true) {
                    router.signOut { Task { await account.load() } }
                }
            }
        } else {
            SettingsCard(footer: NSLocalizedString("Your Apple ID signs the apps you install.", comment: "")) {
                SettingsButton(NSLocalizedString("Sign In with Apple ID", comment: ""), icon: "person.crop.circle.fill", tint: .sideStorePrimary,
                               value: account.isBusy ? NSLocalizedString("Signing in…", comment: "") : nil, accessory: .chevron) {
                    Task { await account.signIn(from: router) }
                }
                .disabled(account.isBusy)
                SettingsLink(NSLocalizedString("Saved Apple IDs", comment: ""), icon: "person.2.fill", tint: .blue) { AccountsView() }
            }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        switch account.status {
        case .completed:
            EmptyView()
        case .checking:
            HStack(spacing: 14) {
                ProgressView().frame(width: 32, height: 32)
                Text(NSLocalizedString("Checking your account…", comment: "")).foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        case .actionRequired:
            SettingsButton(NSLocalizedString("Finish Setup", comment: ""), icon: "exclamationmark", tint: .orange,
                           detail: NSLocalizedString("Your device or certificate still has to be registered.", comment: ""), accessory: .chevron) {
                Task { await account.finish(from: router) }
            }
        }
    }

    private var deviceCard: some View {
        SettingsCard(NSLocalizedString("Your iPhone", comment: "")) {
            SettingsLink(NSLocalizedString("Connection", comment: ""), icon: "wifi", tint: .blue, value: connection.mode.title) {
                ConnectionConfigView()
            }
            SettingsLink(NSLocalizedString("Pairing", comment: ""), icon: "lock.iphone", tint: .green) { PairingFileManagementView() }
        }
    }

    private var appsCard: some View {
        SettingsCard(NSLocalizedString("Apps", comment: "")) {
            SettingsLink(NSLocalizedString("Refreshing", comment: ""), icon: "arrow.triangle.2.circlepath", tint: .teal,
                         detail: NSLocalizedString("Background refresh, reminders, Siri", comment: "")) { RefreshSettingsView(router: router) }
            SettingsLink(NSLocalizedString("Installing", comment: ""), icon: "square.and.arrow.down.fill", tint: .indigo,
                         detail: NSLocalizedString("What SideStore asks and checks", comment: "")) { InstallSettingsView() }
            SettingsLink(NSLocalizedString("Signing", comment: ""), icon: "signature", tint: .purple,
                         detail: NSLocalizedString("Certificates, profiles, Anisette", comment: "")) { SigningSettingsView(router: router) }
            SettingsLink(NSLocalizedString("Storage & Backups", comment: ""), icon: "internaldrive.fill", tint: .brown) {
                StorageSettingsView(router: router)
            }
        }
    }

    private var lookCard: some View {
        SettingsCard(NSLocalizedString("Look & Privacy", comment: "")) {
            SettingsLink(NSLocalizedString("Theme", comment: ""), icon: "paintpalette.fill", tint: .pink,
                         value: theme.current?.name ?? NSLocalizedString("Custom", comment: "")) { ThemeGalleryView() }
            SettingsLink(NSLocalizedString("Accent Color", comment: ""), icon: "eyedropper.halffull", tint: .sideStorePrimary) { ThemePickerView() }
            SettingsButton(NSLocalizedString("App Icon", comment: ""), icon: "app.fill", tint: .orange, accessory: .chevron) { router.open(.appIcons) }
            SettingsLink(NSLocalizedString("Live Activities", comment: ""), icon: "platter.filled.top.iphone", tint: .blue) { LiveActivitySettingsView() }
            SettingsLink(NSLocalizedString("App Lock", comment: ""), icon: "faceid", tint: .green) { AppLockSettingsView() }
        }
    }

    private var helpCard: some View {
        SettingsCard(NSLocalizedString("Help", comment: "")) {
            SettingsLink(NSLocalizedString("Troubleshooter", comment: ""), icon: "stethoscope", tint: .red) { TroubleshooterView() }
            SettingsLink(NSLocalizedString("Health Check", comment: ""), icon: "waveform.path.ecg", tint: .teal) { HealthCheckView() }
            SettingsButton(NSLocalizedString("Error Log", comment: ""), icon: "list.bullet.rectangle.fill", tint: .orange, accessory: .chevron) {
                router.open(.errorLog)
            }
            SettingsLink(NSLocalizedString("Setup Guide", comment: ""), icon: "sparkles", tint: .purple) { SetupReplayView() }
            feedbackMenu
        }
    }

    private var feedbackMenu: some View {
        Menu {
            SwiftUI.Button("GitHub") { router.openWeb(AppConstants.URLs.sideStoreIssues) }
            SwiftUI.Button("Discord") { router.openWeb(AppConstants.URLs.sideStoreDiscord) }
            SwiftUI.Button(NSLocalizedString("Email", comment: "")) { router.sendMail() }
        } label: {
            SettingsLabel(NSLocalizedString("Send Feedback", comment: ""), icon: "bubble.left.fill", tint: .blue)
        }
        .buttonStyle(.plain)
    }

    private var moreCard: some View {
        SettingsCard(NSLocalizedString("More", comment: "")) {
            SettingsLink(NSLocalizedString("Advanced", comment: ""), icon: "gearshape.2.fill", tint: .gray) { AdvancedSettingsView() }
            SettingsLink(NSLocalizedString("About", comment: ""), icon: "info", tint: .gray) { AboutSettingsView(router: router) }
        }
    }

    private var versionButton: some View {
        SwiftUI.Button {
            UIPasteboard.general.string = "\(Bundle.Info.activeBundleVersion)\n\(systemVersion)"
            withAnimation { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { withAnimation { copied = false } }
        } label: {
            VStack(spacing: 3) {
                Text(copied ? NSLocalizedString("Copied!", comment: "") : Bundle.Info.activeBundleVersion)
                Text(systemVersion).font(.caption2)
            }
            .font(.footnote)
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(NSLocalizedString("Copies the version", comment: "")))
    }

    private var systemVersion: String {
        "iOS \(UIDevice.current.systemVersion) (\(ProcessInfo.processInfo.operatingSystemBuild))"
    }
}
#endif
