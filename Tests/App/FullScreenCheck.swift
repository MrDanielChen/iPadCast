// Run with a 16:9 full-screen screenshot of the app's 1440p test card.
// A Syphon capture omits the macOS toolbar and cannot catch this regression.
import AppKit

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit(1)
}

guard CommandLine.arguments.count == 2,
      let data = try? Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])),
      let bitmap = NSBitmapImageRep(data: data) else {
    fail("Usage: swift Tests/App/FullScreenCheck.swift <screenshot.png>")
}
let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
guard h >= 900, w * 9 == h * 16 else { fail("Expected a 16:9 display capture at 900p or higher.") }

func rgb(_ x: Int, _ y: Int) -> [CGFloat] {
    guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { fail("Unreadable pixel.") }
    return [c.redComponent, c.greenComponent, c.blueComponent]
}

// The chart itself has a white border. Check the colour bars just inside it.
for bar in 1...6 {
    let x = w * (2 * bar + 1) / 16
    let reference = rgb(x, h / 4)
    guard reference.max()! - reference.min()! > 0.5 else { fail("Expected test card colour bars.") }
    for y in [h / 200, h / 50, h / 25] {
        guard zip(rgb(x, y), reference).allSatisfy({ abs($0 - $1) < 0.08 }) else {
            fail("Obscured test card at (\(x), \(y)). Check the full-screen toolbar.")
        }
    }
}
for (x, y) in [(w / 2, 0), (w / 2, h - 1), (0, h / 2), (w - 1, h / 2)] {
    guard rgb(x, y).min()! > 0.85 else { fail("Missing test card edge at (\(x), \(y)).") }
}
print("Full-screen colour bars and all four edge samples passed at \(w) × \(h).")
