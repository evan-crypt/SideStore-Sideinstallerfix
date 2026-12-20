//
//  DeviceUDIDView.swift
//  SideStore
//

#if os(iOS)
import SwiftUI

struct DeviceUDIDView: View {
    @State private var udid: String?
    @State private var isFetching = false
    @State private var errorText: String?
    @State private var copied = false

    var body: some View {
        ToolScreen(NSLocalizedString("Device UDID", comment: "")) {
            hero

            ToolSection(NSLocalizedString("Your UDID", comment: ""), icon: "number") {
                if let udid {
                    Text(udid)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))

                    SwiftUI.Button {
                        UIPasteboard.general.string = udid
                        copied = true
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                    } label: {
                        Label(copied ? NSLocalizedString("Copied", comment: "") : NSLocalizedString("Copy UDID", comment: ""),
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton(prominent: true)
                } else if let errorText {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                        Text(errorText).font(.callout).foregroundColor(.secondary)
                    }
                } else {
                    Text(NSLocalizedString("Tap below to read your UDID from the device.", comment: ""))
                        .font(.callout).foregroundColor(.secondary)
                }

                SwiftUI.Button {
                    fetch()
                } label: {
                    if isFetching {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label(udid == nil ? NSLocalizedString("Get Device UDID", comment: "") : NSLocalizedString("Refresh", comment: ""),
                              systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                }
                .glassButton(prominent: udid == nil)
                .disabled(isFetching)
            }

            ToolSection(NSLocalizedString("Good to know", comment: ""), icon: "info.circle.fill") {
                SetupBullet(icon: "network", tint: .blue, title: NSLocalizedString("Needs the tunnel", comment: ""),
                            detail: NSLocalizedString("SideStore reads the UDID live from your device, so keep the SideStore tunnel connected.", comment: ""))
                SetupBullet(icon: "number.square", tint: .green, title: NSLocalizedString("What it looks like", comment: ""),
                            detail: NSLocalizedString("A real UDID is 25 characters with one dash (newer devices) or 40 hex characters (older ones). It is not the same as a pairing file identifier.", comment: ""))
                SetupBullet(icon: "lock.shield", tint: .purple, title: NSLocalizedString("Keep it private", comment: ""),
                            detail: NSLocalizedString("Your UDID identifies your device. Only share it with a developer you trust, such as to be added to a provisioning profile.", comment: ""))
            }
        }
        .task { if udid == nil { fetch() } }
    }

    private var hero: some View {
        HStack(spacing: 14) {
            Image(systemName: "number")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 58, height: 58)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [.blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing)))
            VStack(alignment: .leading, spacing: 4) {
                Text(NSLocalizedString("Device UDID", comment: "")).font(.title3.weight(.bold))
                Text(NSLocalizedString("Read and copy your device's unique identifier.", comment: ""))
                    .font(.callout).foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .glassCard(tint: .blue)
    }

    private func fetch() {
        guard !isFetching else { return }
        isFetching = true
        errorText = nil
        Task { @MainActor in
            defer { isFetching = false }
            do {
                let value = try await safeFetchUDID(forceLive: true)
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    errorText = NSLocalizedString("The device didn't return a UDID. Check that the tunnel is connected and try again.", comment: "")
                } else {
                    udid = trimmed
                }
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
#endif
