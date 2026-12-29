import Foundation

@main enum GlassOptionTests {
    static func main() {
        let choices = [GlassOption("gone", "Missing", enabled: false), GlassOption("first", "USB"),
                       GlassOption("reserved", "OBS", enabled: false), GlassOption("last", "USB")]
        func next(_ from: String?, _ by: Int) -> String? {
            GlassOption.next(in: choices, from: from, by: by)
        }
        precondition(next(nil, 0) == "first")
        precondition(next("last", 0) == "last")
        precondition(next("gone", 0) == "first")
        precondition(next("removed", -1) == "last")
        precondition(next("first", -1) == "last")
        precondition(next("last", 1) == "first")
        precondition(next("first", 1) == "last")
        precondition(next("last", -1) == "first")
        precondition(GlassOption.next(in: [choices[0]], from: "gone", by: 1) == nil)
        precondition(GlassOption<String>.next(in: [], from: nil, by: 1) == nil)
        var search = GlassSearch()
        let devices = choices + [GlassOption("system", "System default"), GlassOption("mic", "Studio Mic")]
        precondition(search.match("s", in: devices, at: 1) == "first")
        precondition(search.match("t", in: devices, at: 1.1) == "system")
        precondition(search.match("u", in: devices, at: 1.3) == "mic")
        precondition(search.match("missing", in: devices, at: 3) == nil)
        precondition(search.match("usb", in: devices, at: 4) == "first")
        print("Glass menu IDs, keyboard traversal, unavailable and reserved inputs passed.")
    }
}
