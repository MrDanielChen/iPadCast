import SwiftUI

/// A popover gets first refusal on Escape. Suppress the enclosing panel's
/// cancel shortcut until this trigger has finished dismissing its menu.
struct GlassMenuOpen: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        let other = nextValue()
        value = value || other
    }
}

struct GlassPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [GlassOption<Value>]
    @State private var presented = false

    var body: some View {
        GlassMenuButton(title: title, value: options.first { $0.id == selection }?.name ?? "—",
                        presented: $presented) {
            GlassMenuList(options: options, selection: $selection) { presented = false }
        }
        .disabled(!options.contains(where: \.enabled))
    }
}

struct GlassMenuButton<Items: View>: View {
    let title: String
    let value: String
    @Binding var presented: Bool
    @ViewBuilder let items: () -> Items
    @Environment(\.isEnabled) private var enabled
    @FocusState private var focused: Bool

    var body: some View {
        Button { presented.toggle() } label: {
            HStack(spacing: 6) {
                Text(verbatim: value).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.supportingLabel)
                    .frame(width: 14)
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 28)
        }
        .liquidButton(compact: true)
        .focused($focused)
        .preference(key: GlassMenuOpen.self, value: presented)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .help(value)
        .onKeyPress(keys: [.upArrow, .downArrow, .return]) { _ in
            guard enabled else { return .ignored }
            presented = true
            return .handled
        }
        .popover(isPresented: $presented, arrowEdge: .bottom) {
            items().frostedWindow()
                .onKeyPress(.escape) { presented = false; return .handled }
                .onExitCommand { presented = false }
        }
        .onChange(of: presented) { _, shown in
            if !shown && enabled { focused = true }
        }
        .onChange(of: enabled) { _, on in if !on { presented = false } }
    }
}

/// Keep keyboard focus on actual buttons. Escape and click-away dismiss
/// without committing, and arrows scroll a long device list into view.
struct GlassMenuList<Value: Hashable>: View {
    let options: [GlassOption<Value>]
    @Binding var selection: Value
    let dismiss: () -> Void
    @FocusState private var focused: Value?
    @State private var prefix = ""
    @State private var lastKey = Date.distantPast

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(options) { option in
                        row(option).id(option.id)
                    }
                }
                .padding(6)
                .padding(.trailing, options.count > 8 ? 14 : 0)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: 264, height: CGFloat(min(8, options.count)) * 32 + 10)
            .task(id: options) {
                // Wait for the popover to lay out the rows before revealing
                // a selection that starts below the first eight items.
                await Task.yield()
                guard !Task.isCancelled else { return }
                focused = GlassOption.next(in: options, from: focused ?? selection, by: 0)
                if let focused { proxy.scrollTo(focused, anchor: .center) }
            }
            .onChange(of: focused) { _, id in if let id { proxy.scrollTo(id) } }
            .onKeyPress(keys: [.downArrow, .upArrow, .return]) { key in
                if key.key == .return {
                    guard let focused else { return .ignored }
                    choose(focused)
                } else {
                    focused = GlassOption.next(in: options, from: focused, by: key.key == .downArrow ? 1 : -1)
                }
                return .handled
            }
            .onKeyPress(characters: .alphanumerics) { key in
                guard key.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
                let now = Date()
                if now.timeIntervalSince(lastKey) > 0.75 { prefix = "" }
                lastKey = now
                prefix += key.characters
                if let row = options.first(where: { $0.enabled && $0.name.localizedStandardContains(prefix) }) {
                    focused = row.id
                }
                return .handled
            }
        }
    }

    private func choose(_ value: Value) {
        guard options.contains(where: { $0.id == value && $0.enabled }) else { return }
        if value != selection { selection = value }
        dismiss()
    }

    private func row(_ option: GlassOption<Value>) -> some View {
        let current = selection == option.id
        return Button { choose(option.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.callout.weight(.semibold))
                    .frame(width: 14).opacity(current ? 1 : 0)
                Text(verbatim: option.name).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background {
                if current { GlassLens(finish: .selected, radius: 10) }
            }
        }
        .liquidButton(compact: true, bare: true, radius: 10)
        .focused($focused, equals: option.id)
        .disabled(!option.enabled)
        .accessibilityLabel(option.name)
        .accessibilityAddTraits(current ? .isSelected : [])
        .help(option.hint ?? option.name)
    }
}

struct GlassSegments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [GlassOption<Value>]
    @Namespace private var lens
    @FocusState private var focused: Value?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { item in
                let active = item.id == selection
                Button {
                    if !active { selection = item.id }
                } label: {
                    Group {
                        if let symbol = item.symbol {
                            GlassSymbol(name: symbol).font(.system(size: 14, weight: .medium))
                        } else {
                            Text(verbatim: item.name).font(.callout.weight(active ? .semibold : .regular))
                                .lineLimit(1).minimumScaleFactor(0.83)
                        }
                    }
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background {
                            if active {
                                GlassLens(finish: .selected)
                                    .matchedGeometryEffect(id: "selector", in: lens)
                            }
                        }
                }
                .liquidButton(compact: true, bare: true)
                .disabled(!item.enabled)
                .focused($focused, equals: item.id)
                .accessibilityLabel(item.hint ?? item.name)
                .accessibilityAddTraits(active ? .isSelected : [])
                .help(item.hint ?? item.name)
            }
        }
        .padding(2)
        .background { GlassLens(finish: .well) }
        .smoothChange(selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
            guard let next = GlassOption.next(in: options, from: focused ?? selection,
                                              by: key.key == .rightArrow ? 1 : -1) else { return .ignored }
            if next != selection { selection = next }
            focused = next
            return .handled
        }
    }
}
