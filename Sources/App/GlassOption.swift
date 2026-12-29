import Foundation

/// The identifier, never the (possibly truncated or duplicated) device
/// name, determines selection. Re-evaluate enabled items after hot-plug.
struct GlassOption<Value: Hashable>: Identifiable, Equatable {
    let id: Value
    let name: String
    let hint: String?
    let symbol: String?
    let enabled: Bool

    init(_ id: Value, _ name: String, hint: String? = nil, symbol: String? = nil, enabled: Bool = true) {
        self.id = id
        self.name = name
        self.hint = hint
        self.symbol = symbol
        self.enabled = enabled
    }

    static func next(in rows: [Self], from current: Value?, by delta: Int) -> Value? {
        let available = rows.filter(\.enabled)
        guard let first = available.first, let last = available.last else { return nil }
        guard let index = available.firstIndex(where: { $0.id == current }) else {
            return delta < 0 ? last.id : first.id
        }
        let count = available.count
        return available[(index + (delta % count) + count) % count].id
    }
}
