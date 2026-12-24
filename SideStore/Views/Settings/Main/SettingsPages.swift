//
//  SettingsPages.swift
//  SideStore
//

#if os(iOS)
import Minimuxer
import SwiftUI

struct RefreshSettingsView: View {
    let router: SettingsRouter

    @StateObject private var store = SettingsStore()
    @ObservedObject private var connection = ConnectionConfig.shared
    @State private var keepAlive = UserDefaults.standard.isBackgroundServiceEnabled
    @State private var keepAliveMode = UserDefaults.standard.backgroundServiceMode

    private var canRemoveLimit: Bool {
        UserDefaults.standard.isCowExploitSupported || !ProcessInfo().sparseRestorePatched
    }

    var body: some View {
        SettingsPage(NSLocalizedString("Refreshing", comment: "")) {
            SettingsCard(NSLocalizedString("Automatic", comment: "")) {
                SettingsToggle(NSLocalizedString("Background Refresh", comment: ""),
                               detail: NSLocalizedString("Refreshes apps on Wi-Fi while SideStore is in the background.", comment: ""),
                               isOn: store.bind(\.isBackgroundRefreshEnabled))
                SettingsToggle(NSLocalizedString("Refresh When Opened", comment: ""),
                               detail: NSLocalizedString("Refreshes apps that expire soon when you open SideStore.", comment: ""),
                               isOn: store.bind(\.smartRefreshEnabled))
                if UserDefaults.standard.smartRefreshEnabled {
                    SettingsPicker(NSLocalizedString("Expiring Within", comment: ""), selection: store.bind(\.smartRefreshDays),
                                   options: (1...6).map { ($0, $0 == 1 ? NSLocalizedString("1 day", comment: "") : String(format: NSLocalizedString("%d days", comment: ""), $0)) })
                }
                SettingsToggle(NSLocalizedString("Keep Screen Awake", comment: ""),
                               detail: NSLocalizedString("While installing or refreshing.", comment: ""),
                               isOn: store.bind(\.isIdleTimeoutDisableEnabled))
            }

            SettingsCard {
                SettingsLink(NSLocalizedString("Reminders", comment: ""), icon: "bell.badge.fill", tint: .orange) { RemindersView() }
                SettingsButton(NSLocalizedString("Add to Siri", comment: ""), icon: "mic.fill", tint: .purple, accessory: .chevron) { router.addToSiri() }
                SettingsButton(NSLocalizedString("Refresh History", comment: ""), icon: "clock.fill", tint: .teal, accessory: .chevron) {
                    router.open(.refreshAttempts)
                }
            }

            SettingsCard(NSLocalizedString("Stay Running", comment: ""),
                         footer: NSLocalizedString("Keeps SideStore alive in the background until its work is done.", comment: "")) {
                SettingsToggle(NSLocalizedString("Background Keepalive", comment: ""), isOn: Binding(
                    get: { keepAlive },
                    set: { keepAlive = $0; BackgroundServiceManager.setEnabled($0) }
                ))
                if keepAlive {
                    SettingsPicker(NSLocalizedString("Method", comment: ""), selection: Binding(
                        get: { keepAliveMode },
                        set: { keepAliveMode = $0; BackgroundServiceManager.switchTo(mode: $0) }
                    ), options: BackgroundServiceMode.allCases.map { ($0, $0.displayName) })
                }
            }

            if connection.mode != .direct {
                CellularSettingsCard(store: store)
            }

            if canRemoveLimit {
                SettingsCard(footer: NSLocalizedString("Only works while your iPhone has the 3-app limit removed.", comment: "")) {
                    SettingsToggle(NSLocalizedString("Ignore the 3-App Limit", comment: ""), isOn: Binding(
                        get: { UserDefaults.standard.isAppLimitDisabled },
                        set: { value in
                            store.bind(\.isAppLimitDisabled).wrappedValue = value
                            if UserDefaults.standard.activeAppsLimit != nil {
                                UserDefaults.standard.activeAppsLimit = InstalledApp.freeAccountActiveAppsLimit
                            }
                        }
                    ))
                }
            }
        }
    }
}

private struct CellularSettingsCard: View {
    @ObservedObject var store: SettingsStore
    private let manager = CellularRefreshManager.shared

    private var onDelay: Double { manager.turnOnDataBaseDelayOverride ?? AppConstants.Shortcuts.defaultTurnOnDataBaseDelay }
    private var offDelay: Double { manager.turnOffDataBaseDelayOverride ?? AppConstants.Shortcuts.defaultTurnOffDataBaseDelay }

    var body: some View {
        SettingsCard(NSLocalizedString("Cellular Refresh", comment: ""),
                     footer: NSLocalizedString("Runs two shortcuts that turn mobile data off and on again around a refresh. Doesn't work with WireGuard.", comment: "")) {
            SettingsToggle(NSLocalizedString("Refresh on Mobile Data", comment: ""), isOn: store.bind(\.isCellularRefreshEnabled))
            if UserDefaults.standard.isCellularRefreshEnabled {
                SettingsButton(NSLocalizedString("“Data On” Shortcut", comment: ""), value: manager.turnOnDataShortcutName, accessory: .chevron) {
                    edit(NSLocalizedString("“Data On” Shortcut", comment: ""), text: manager.turnOnDataShortcutName) { manager.setTurnOnDataShortcutName($0) }
                }
                SettingsButton(NSLocalizedString("“Data Off” Shortcut", comment: ""), value: manager.turnOffDataShortcutName, accessory: .chevron) {
                    edit(NSLocalizedString("“Data Off” Shortcut", comment: ""), text: manager.turnOffDataShortcutName) { manager.setTurnOffDataShortcutName($0) }
                }
                SettingsButton(NSLocalizedString("Wait After Data On", comment: ""), value: "\(onDelay) s", accessory: .chevron) {
                    edit(NSLocalizedString("Seconds to wait", comment: ""), text: String(onDelay)) { manager.setTurnOnDataBaseDelayOverride(Double($0)) }
                }
                SettingsButton(NSLocalizedString("Wait After Data Off", comment: ""), value: "\(offDelay) s", accessory: .chevron) {
                    edit(NSLocalizedString("Seconds to wait", comment: ""), text: String(offDelay)) { manager.setTurnOffDataBaseDelayOverride(Double($0)) }
                }
                SettingsButton(NSLocalizedString("Reset to Defaults", comment: ""), isRed: true) {
                    store.objectWillChange.send()
                    manager.resetToDefaults()
                }
            }
        }
    }

    private func edit(_ title: String, text: String, save: @escaping (String) -> Void) {
        UIGlass.prompt(title: title, text: text, action: NSLocalizedString("Save", comment: "")) { value in
            store.objectWillChange.send()
            save(value)
        }
    }
}

struct InstallSettingsView: View {
    @StateObject private var store = SettingsStore()
    @State private var isFree = false

    private var defaults: UserDefaults { .standard }

    var body: some View {
        SettingsPage(NSLocalizedString("Installing", comment: "")) {
            SettingsCard(NSLocalizedString("General", comment: "")) {
                SettingsToggle(NSLocalizedString("Confirm Before Installing", comment: ""), isOn: store.bind(\.isInstallConfirmationEnabled))
                SettingsToggle(NSLocalizedString("Open App When Done", comment: ""), isOn: store.bind(\.isAutoLaunchAppAfterInstallEnabled))
                SettingsPicker(NSLocalizedString("Import From", comment: ""), selection: store.bind(\.appImportSourceMode),
                               options: AppImportSourceMode.allCases.map { ($0, $0.displayName) })
                SettingsPicker(NSLocalizedString("App Extensions", comment: ""), selection: store.bind(\.customizeAppExtensions),
                               options: AppExtensionCustomization.allCases.map { ($0, $0.displayName) })
                SettingsLink(NSLocalizedString("Install Doctor", comment: ""),
                             detail: NSLocalizedString("Explains failed installs and can fix them", comment: "")) { InstallDoctorSettingsView() }
            }

            SettingsCard(NSLocalizedString("Ask Me to Change", comment: ""),
                         footer: NSLocalizedString("SideStore stops before each install so you can edit what you turn on here.", comment: "")) {
                SettingsToggle(NSLocalizedString("App Icon", comment: ""), isOn: store.bind(\.customizeAppIcon))
                SettingsToggle(NSLocalizedString("App ID", comment: ""), isOn: defaults.customizeInfoPlist ? .constant(true) : store.bind(\.customizeAppId))
                    .disabled(defaults.customizeInfoPlist)
                SettingsToggle(NSLocalizedString("Info.plist", comment: ""), isOn: store.bind(\.customizeInfoPlist))
                if defaults.customizeInfoPlist {
                    SettingsToggle(NSLocalizedString("Info.plist in a Sheet", comment: ""), isOn: store.bind(\.preferSheetForInfoPlistCustomization))
                }
                SettingsToggle(NSLocalizedString("Entitlements", comment: ""), isOn: store.bind(\.customizeEntitlements))
                if defaults.customizeEntitlements {
                    SettingsToggle(NSLocalizedString("Entitlements in a Sheet", comment: ""), isOn: store.bind(\.preferSheetForEntitlementsCustomization))
                }
                SettingsToggle(NSLocalizedString("Provisioning Profile", comment: ""), isOn: store.bind(\.customizeProvisioningProfile))
            }

            SettingsCard(NSLocalizedString("Files", comment: "")) {
                SettingsToggle(NSLocalizedString("Install as IPA", comment: ""),
                               detail: NSLocalizedString("About 40% faster, but needs more free space while installing.", comment: ""),
                               isOn: store.bind(\.preferResignedIPA))
                SettingsToggle(NSLocalizedString("Save Signed IPAs", comment: ""), isOn: store.bind(\.isExportResignedAppEnabled))
                SettingsToggle(NSLocalizedString("Fix App Group IDs", comment: ""),
                               detail: isFree ? NSLocalizedString("Always on for free accounts.", comment: "") : nil,
                               isOn: isFree ? .constant(true) : store.bind(\.autoFixAppGroupIDs))
                    .disabled(isFree)
                SettingsToggle(NSLocalizedString("Forget Changes on Uninstall", comment: ""),
                               detail: NSLocalizedString("Clears the profile, certificate and edits saved for an app you delete.", comment: ""),
                               isOn: store.bind(\.isClearCustomizationsOnUninstallEnabled))
            }

            SettingsCard(NSLocalizedString("Safety Checks", comment: ""),
                         footer: NSLocalizedString("Compares each download with what its source promised.", comment: "")) {
                SettingsToggle(NSLocalizedString("Check Apps", comment: ""), isOn: flip(\.appVerificationDisabled))
                if !defaults.appVerificationDisabled {
                    SettingsToggle(NSLocalizedString("Bundle ID", comment: ""), isOn: store.bind(\.isBundleIDVerificationEnabled))
                    SettingsToggle(NSLocalizedString("iOS Version", comment: ""), isOn: store.bind(\.isiOSVersionVerificationEnabled))
                    SettingsToggle(NSLocalizedString("App Version", comment: ""), isOn: store.bind(\.isAppVersionVerificationEnabled))
                    SettingsToggle(NSLocalizedString("Checksum", comment: ""), isOn: store.bind(\.isChecksumVerificationEnabled))
                    SettingsToggle(NSLocalizedString("File Size", comment: ""), isOn: store.bind(\.isFileSizeVerificationEnabled))
                    SettingsToggle(NSLocalizedString("Permissions", comment: ""), isOn: flip(\.permissionCheckingDisabled))
                }
            }
        }
        .task { isFree = (try? await AuthManager.shared.getAuthenticatedTeam())?.type == .free }
    }

    private func flip(_ path: ReferenceWritableKeyPath<UserDefaults, Bool>) -> Binding<Bool> {
        let source = store.bind(path)
        return Binding(get: { !source.wrappedValue }, set: { source.wrappedValue = !$0 })
    }
}

struct SigningSettingsView: View {
    let router: SettingsRouter

    @State private var onDevice = UserDefaults.standard.useOnDeviceAnisette
    @State private var showRestart = false

    var body: some View {
        SettingsPage(NSLocalizedString("Signing", comment: "")) {
            SettingsCard(NSLocalizedString("Apple Developer", comment: "")) {
                SettingsLink(NSLocalizedString("Certificates", comment: ""), icon: "checkmark.seal.fill", tint: .mint) {
                    CertificatesView(presentingViewController: router.controller)
                }
                SettingsLink(NSLocalizedString("Profiles", comment: ""), icon: "doc.text.fill", tint: .blue) {
                    ProfileManagementView(presentingViewController: router.controller)
                }
                SettingsLink(NSLocalizedString("App IDs", comment: ""), icon: "number.square.fill", tint: .orange) { AppIDManagerView() }
                SettingsLink(NSLocalizedString("Developer Portal", comment: ""), icon: "globe", tint: .indigo) {
                    DeveloperServicesView(presentingViewController: router.controller)
                }
                SettingsLink(NSLocalizedString("Sign with a .p12", comment: ""), icon: "signature", tint: .purple) { CertificateSignerView() }
            }

            SettingsCard(NSLocalizedString("Anisette", comment: ""),
                         footer: NSLocalizedString("Anisette data proves to Apple that the sign-in comes from a real device.", comment: "")) {
                SettingsToggle(NSLocalizedString("On-Device Anisette", comment: ""),
                               detail: NSLocalizedString("Makes it on this iPhone instead of asking a server.", comment: ""),
                               isOn: Binding(get: { onDevice }, set: { onDevice = $0; showRestart = true }))
                if !UserDefaults.standard.useOnDeviceAnisette {
                    SettingsLink(NSLocalizedString("Anisette Servers", comment: ""), icon: "server.rack", tint: .teal) {
                        AnisetteServersView(selected: UserDefaults.standard.menuAnisetteURL) {
                            router.toast(NSLocalizedString("Cleared adi.pb!", comment: ""), detail: NSLocalizedString("Sign in again to finish.", comment: ""))
                        }
                    }
                }
                SettingsLink(NSLocalizedString("Client Details", comment: ""), icon: "desktopcomputer", tint: .gray) { AnisetteDataView() }
                SettingsButton(NSLocalizedString("Reset adi.pb", comment: ""), icon: "trash.fill", tint: .red, isRed: true) { router.resetADI() }
            }

            SettingsCard {
                SettingsLink(NSLocalizedString("SideSign", comment: ""), icon: "pencil.and.outline", tint: .gray,
                             detail: NSLocalizedString("How SideStore introduces itself to Apple", comment: "")) { SideSignConfigurationView() }
            }
        }
        .alert(NSLocalizedString("Restart Required", comment: ""), isPresented: $showRestart) {
            SwiftUI.Button(NSLocalizedString("Restart Now", comment: ""), role: .destructive) {
                Task {
                    await AuthManager.shared.signOut(keepCertificate: true, keepAnisetteData: false)
                    UserDefaults.standard.useOnDeviceAnisette = onDevice
                    UserDefaults.standard.synchronize()
                    exit(0)
                }
            }
            SwiftUI.Button(NSLocalizedString("Cancel", comment: ""), role: .cancel) { onDevice = UserDefaults.standard.useOnDeviceAnisette }
        } message: {
            Text(NSLocalizedString("Changing this signs you out and closes SideStore.", comment: ""))
        }
    }
}

struct StorageSettingsView: View {
    let router: SettingsRouter

    @StateObject private var store = SettingsStore()
    @State private var cacheSize: String?
    @State private var showClear = false

    var body: some View {
        SettingsPage(NSLocalizedString("Storage & Backups", comment: "")) {
            SettingsCard(NSLocalizedString("Storage", comment: ""),
                         footer: NSLocalizedString("Clearing removes temporary files and backups of apps you've uninstalled.", comment: "")) {
                SettingsButton(NSLocalizedString("Storage Explorer", comment: ""), icon: "chart.pie.fill", tint: .blue, accessory: .chevron) { router.openFolder() }
                SettingsLink(NSLocalizedString("Saved App Files", comment: ""), icon: "shippingbox.fill", tint: .brown) { CacheManagementView() }
                SettingsButton(NSLocalizedString("Clear Cache", comment: ""), icon: "trash.fill", tint: .red, value: cacheSize, isRed: true) { showClear = true }
            }

            SettingsCard(NSLocalizedString("Backups", comment: "")) {
                SettingsLink(NSLocalizedString("Backup & Restore", comment: ""), icon: "externaldrive.fill", tint: .green,
                             detail: NSLocalizedString("SideStore's own data and account", comment: "")) { BackupAndRestoreView() }
                SettingsLink(NSLocalizedString("Older App Versions", comment: ""), icon: "clock.arrow.circlepath", tint: .orange) { BackupsView() }
                SettingsToggle(NSLocalizedString("Skip Files That Can't Be Copied", comment: ""), isOn: store.bind(\.skipNonCopyableBackupFiles))
            }
        }
        .onAppear(perform: measure)
        .confirmationDialog(NSLocalizedString("Clear SideStore's cache?", comment: ""), isPresented: $showClear, titleVisibility: .visible) {
            SwiftUI.Button(NSLocalizedString("Clear Cache", comment: ""), role: .destructive, action: clear)
        }
    }

    private func measure() {
        CacheManager.shared.formattedCacheSize { size in
            DispatchQueue.main.async { cacheSize = size }
        }
    }

    private func clear() {
        AppManager.shared.clearAppCache { result in
            DispatchQueue.main.async {
                if case .failure(let error) = result { router.toast(error.localizedDescription) }
                measure()
            }
        }
    }
}

struct AdvancedSettingsView: View {
    @State private var backend = selectedGatewayBackendCache
    @State private var pending: GatewayBackend?

    var body: some View {
        SettingsPage(NSLocalizedString("Advanced", comment: "")) {
            SettingsCard(NSLocalizedString("Network", comment: "")) {
                SettingsLink(NSLocalizedString("SideJITServer", comment: ""), icon: "bolt.fill", tint: .yellow) { SideJITServerConfigView() }
                SettingsLink(NSLocalizedString("Network Discovery", comment: ""), icon: "dot.radiowaves.left.and.right", tint: .blue) { BonjourDiscoveryView() }
                SettingsLink(NSLocalizedString("Wireless Pairing", comment: ""), icon: "antenna.radiowaves.left.and.right", tint: .green) { WirelessPairView() }
            }

            SettingsCard(NSLocalizedString("Device Library", comment: ""),
                         footer: NSLocalizedString("Connecting without a VPN only works with idevice.", comment: "")) {
                ForEach(GatewayBackend.allCases, id: \.self) { option in
                    SwiftUI.Button { pick(option) } label: {
                        HStack {
                            Text(option.rawValue).foregroundColor(.primary)
                            Spacer()
                            if backend == option {
                                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundColor(.sideStorePrimary)
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if UserDefaults.standard.isDebugModeEnabled {
                SettingsCard(NSLocalizedString("For Developers", comment: "")) {
                    SettingsLink(NSLocalizedString("Developer Options", comment: ""), icon: "hammer.fill", tint: .gray) { DeveloperOptionsView() }
                    SettingsLink(NSLocalizedString("Experimental Features", comment: ""), icon: "flask.fill", tint: .purple) { ExperimentalFeaturesView() }
                }
            }
        }
        .alert(NSLocalizedString("Restart Required", comment: ""),
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { option in
            SwiftUI.Button(NSLocalizedString("Restart Now", comment: ""), role: .destructive) {
                save(option)
                UserDefaults.standard.synchronize()
                exit(0)
            }
            SwiftUI.Button(NSLocalizedString("Cancel", comment: ""), role: .cancel) {}
        } message: { _ in
            Text(NSLocalizedString("SideStore has to restart to change its device library.", comment: ""))
        }
    }

    private func pick(_ option: GatewayBackend) {
        guard option != backend else { return }
        if UserDefaults.standard.isMinimuxerBackendHotswapEnabled {
            save(option)
            syncMinimuxerBackendFromUserDefaults()
        } else {
            pending = option
        }
    }

    private func save(_ option: GatewayBackend) {
        backend = option
        UserDefaults.standard.minimuxerGatewayBackend = option.rawValue
    }
}

struct AboutSettingsView: View {
    let router: SettingsRouter

    var body: some View {
        SettingsPage(NSLocalizedString("About", comment: "")) {
            SettingsCard(NSLocalizedString("SideStore Team", comment: "")) {
                link(NSLocalizedString("Support on Patreon", comment: ""), icon: "heart.fill", tint: .pink, url: "https://www.patreon.com/SideStoreIO")
                link(NSLocalizedString("Website", comment: ""), icon: "globe", tint: .blue, url: "https://sidestore.io")
                link("GitHub", icon: "chevron.left.forwardslash.chevron.right", tint: .gray, url: "https://github.com/SideStore")
                link("Mastodon", icon: "bubble.left.and.bubble.right.fill", tint: .purple, url: "https://fosstodon.org/@sidestoreio")
                link("Threads", icon: "at", tint: .black, url: "https://www.threads.net/@sidestore.io")
                link("Twitter", icon: "bird.fill", tint: .cyan, url: "https://twitter.com/sidestoreio")
            }

            SettingsCard(NSLocalizedString("Credits", comment: "")) {
                SettingsLabel(NSLocalizedString("Developers", comment: ""), value: "SideStore Team")
                SettingsLabel(NSLocalizedString("UI Designer", comment: ""), value: "Fabian (thdev)")
                SettingsLabel(NSLocalizedString("Asset Designer", comment: ""), value: "Chris (LitRitt)")
                link(NSLocalizedString("Connecting Without a VPN", comment: ""), detail: "SideInstaller (FrizzleM)", url: "https://github.com/FrizzleM/SideInstaller")
                link(NSLocalizedString("No-VPN Research", comment: ""), detail: "ldprobe (zhosix)", url: "https://github.com/zhosix/ldprobe")
                SettingsButton(NSLocalizedString("Licenses", comment: ""), accessory: .chevron) { router.open(.licenses) }
            }
        }
    }

    private func link(_ title: String, icon: String? = nil, tint: Color = .gray, detail: String? = nil, url: String) -> some View {
        SettingsButton(title, icon: icon, tint: tint, detail: detail, accessory: .link) {
            if let url = URL(string: url) { router.openWeb(url) }
        }
    }
}
#endif
