import SwiftUI
import AppKit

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
    @State private var host = GlassMenuHost()

    var body: some View {
        GlassMenuButton(title: title, value: options.first { $0.id == selection }?.name ?? "—",
                        presented: $presented) {
            GlassMenuList(options: options, selection: $selection, host: host) { presented = false }
        }
        .background(GlassTriggerAnchor(host: host))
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
    @State private var closing = false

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
        .focusable(true, interactions: .edit)
        .focused($focused)
        .preference(key: GlassMenuOpen.self, value: presented || closing)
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
            guard !shown else { return }
            // Do not re-enable the parent's cancel action in the key event
            // that closed this popover.
            closing = true
            DispatchQueue.main.async {
                closing = false
                if enabled && !presented { focused = true }
            }
        }
        .onChange(of: enabled) { _, on in if !on { presented = false } }
    }
}

/// Keep keyboard focus on actual buttons. Escape and click-away dismiss
/// without committing, and arrows scroll a long device list into view.
struct GlassMenuList<Value: Hashable>: View {
    let options: [GlassOption<Value>]
    @Binding var selection: Value
    var host: GlassMenuHost? = nil
    let dismiss: () -> Void
    @FocusState private var focused: Value?
    @State private var highlight: Value?
    @State private var search = GlassSearch()
    @State private var positioned = false

    private var visibleRows: Int { min(8, options.count) }

    // Open on whole rows with the selection near the middle. The visible
    // portion should not depend on whether the window already has focus.
    private var openingAnchor: UnitPoint {
        let range = options.count - visibleRows
        guard range > 0, let index = options.firstIndex(where: { $0.id == selection }) else { return .top }
        let first = min(range, max(0, index - visibleRows / 2))
        return UnitPoint(x: 0, y: CGFloat(first) / CGFloat(range))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(options) { option in
                        row(option).id(option.id)
                    }
                }
                .padding(6)
                .padding(.trailing, options.count > visibleRows ? 14 : 0)
            }
            .defaultScrollAnchor(openingAnchor)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: 264, height: CGFloat(visibleRows) * 32 + 10)
            .task(id: options) {
                // On first open use the selected device, even if AppKit
                // focused the first button. Preserve focus on hot-plug.
                await Task.yield()
                guard !Task.isCancelled else { return }
                let current = positioned ? (highlight ?? selection) : selection
                let target = GlassOption.next(in: options, from: current, by: 0)
                positioned = true
                highlight = target
                focused = target
                if let target { proxy.scrollTo(target) }
            }
            .onChange(of: highlight) { _, id in
                if positioned, let id { focused = id; proxy.scrollTo(id) }
            }
            .onChange(of: focused) { _, id in
                if positioned, let id { highlight = id }
            }
            .background {
                if let host {
                    GlassMenuKeys(host: host) { event in
                        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
                        switch event.keyCode {
                        case 53: dismiss()
                        case 36, 76, 49:
                            if let target = highlight { choose(target) }
                        case 125, 126:
                            search = GlassSearch()
                            highlight = GlassOption.next(in: options, from: highlight ?? selection,
                                                         by: event.keyCode == 125 ? 1 : -1)
                        default:
                            guard let text = event.characters, !text.isEmpty,
                                  text.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) })
                            else { return false }
                            if let id = search.match(text, in: options, at: event.timestamp) { highlight = id }
                        }
                        return true
                    }
                }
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
        .focusable(true, interactions: .edit)
        .focused($focused, equals: option.id)
        .overlay {
            if highlight == option.id && focused == nil {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .disabled(!option.enabled)
        .accessibilityLabel(option.name)
        .accessibilityAddTraits(current ? .isSelected : [])
        .help(option.hint ?? option.name)
    }
}

// Popovers can leave the sheet as the key window when full keyboard
// access is off. Consume navigation before its default/cancel equivalents.
// Never observe other apps, unrelated windows or a closed menu.
final class GlassMenuHost {
    weak var trigger: NSView?
}

private struct GlassTriggerAnchor: NSViewRepresentable {
    let host: GlassMenuHost
    func makeNSView(context: Context) -> NSView {
        let anchor = NSView(frame: .zero)
        host.trigger = anchor
        return anchor
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

private struct GlassMenuKeys: NSViewRepresentable {
    let host: GlassMenuHost
    let handle: (NSEvent) -> Bool

    final class Anchor: NSView {
        weak var host: GlassMenuHost?
        var handle: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, window.isVisible,
                      let target = event.window ?? NSApp.keyWindow,
                      target === window || target === self.host?.trigger?.window,
                      self.handle?(event) == true else { return event }
                return nil
            }
        }

        func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Anchor { Anchor(frame: .zero) }
    func updateNSView(_ view: Anchor, context: Context) {
        view.host = host
        view.handle = handle
    }
    static func dismantleNSView(_ view: Anchor, coordinator: ()) {
        view.removeMonitor()
        view.handle = nil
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
