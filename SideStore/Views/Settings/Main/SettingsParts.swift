//
//  SettingsParts.swift
//  SideStore
//

#if os(iOS)
import SwiftUI

@MainActor
final class SettingsStore: ObservableObject {
    func bind<Value>(_ path: ReferenceWritableKeyPath<UserDefaults, Value>) -> Binding<Value> {
        Binding(
            get: { UserDefaults.standard[keyPath: path] },
            set: { value in
                self.objectWillChange.send()
                UserDefaults.standard[keyPath: path] = value
            }
        )
    }
}

private struct DividedRows: _VariadicView_MultiViewRoot {
    @ViewBuilder
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        ForEach(children) { child in
            child
            if child.id != last {
                Divider().padding(.leading, 16)
            }
        }
    }
}

struct SettingsCard<Content: View>: View {
    let title: String?
    let footer: String?
    let content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.headline)
                    .padding(.horizontal, 6)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                _VariadicView.Tree(DividedRows()) { content }
            }
            .glassCard(cornerRadius: 22)
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsPage<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ZStack {
            SideStoreBackground()
            ScrollView {
                VStack(spacing: 24) { content }
                    .padding(16)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsLabel: View {
    enum Accessory { case none, chevron, link }

    let icon: String?
    let tint: Color
    let title: String
    let detail: String?
    let value: String?
    let accessory: Accessory
    let isRed: Bool

    init(_ title: String, icon: String? = nil, tint: Color = .gray, detail: String? = nil,
         value: String? = nil, accessory: Accessory = .none, isRed: Bool = false) {
        self.title = title
        self.icon = icon
        self.tint = tint
        self.detail = detail
        self.value = value
        self.accessory = accessory
        self.isRed = isRed
    }

    var body: some View {
        HStack(spacing: 14) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .background(tint, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundColor(isRed ? .red : .primary)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            switch accessory {
            case .none: EmptyView()
            case .chevron: mark("chevron.right")
            case .link: mark("arrow.up.right")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private func mark(_ name: String) -> some View {
        Image(systemName: name)
            .font(.footnote.weight(.semibold))
            .foregroundColor(Color(UIColor.tertiaryLabel))
            .accessibilityHidden(true)
    }
}

struct SettingsLink<Destination: View>: View {
    let label: SettingsLabel
    let destination: () -> Destination

    init(_ title: String, icon: String? = nil, tint: Color = .gray, detail: String? = nil, value: String? = nil,
         @ViewBuilder destination: @escaping () -> Destination) {
        self.label = SettingsLabel(title, icon: icon, tint: tint, detail: detail, value: value, accessory: .chevron)
        self.destination = destination
    }

    var body: some View {
        NavigationLink(destination: LazyPage(build: destination)) { label }
            .buttonStyle(.plain)
    }
}

private struct LazyPage<Content: View>: View {
    let build: () -> Content
    var body: some View { build() }
}

struct SettingsButton: View {
    let label: SettingsLabel
    let action: () -> Void

    init(_ title: String, icon: String? = nil, tint: Color = .gray, detail: String? = nil, value: String? = nil,
         accessory: SettingsLabel.Accessory = .none, isRed: Bool = false, action: @escaping () -> Void) {
        self.label = SettingsLabel(title, icon: icon, tint: tint, detail: detail, value: value, accessory: accessory, isRed: isRed)
        self.action = action
    }

    var body: some View {
        SwiftUI.Button(action: action) { label }
            .buttonStyle(.plain)
    }
}

struct SettingsToggle: View {
    let title: String
    let detail: String?
    let isOn: Binding<Bool>

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self.isOn = isOn
    }

    var body: some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .tint(.sideStorePrimary)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(minHeight: 52)
    }
}

struct SettingsPicker<Value: Hashable>: View {
    let title: String
    let selection: Binding<Value>
    let options: [(value: Value, name: String)]

    init(_ title: String, selection: Binding<Value>, options: [(value: Value, name: String)]) {
        self.title = title
        self.selection = selection
        self.options = options
    }

    var body: some View {
        HStack {
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Picker(title, selection: selection) {
                ForEach(options, id: \.value) { Text($0.name).tag($0.value) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }
}
#endif
