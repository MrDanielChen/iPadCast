import SwiftUI

struct Preferences: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var loc: Language
    @Environment(\.dismiss) var dismiss
    @State var options: Options
    @State private var selection = "auto"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(loc("Settings")).font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 15) {
                GridRow {
                    Text(loc("Language"))
                    Picker(loc("Language"), selection: $selection) {
                        Text(loc("System default")).tag("auto")
                        Text("English").tag("en")
                        Text(verbatim: loc.nativeName("zh-HK")).tag("zh-HK")
                        Text(verbatim: loc.nativeName("zh-Hans")).tag("zh-Hans")
                    }.labelsHidden()
                }
                GridRow {
                    Text(loc("Receiver name"))
                    TextField(loc("Receiver name"), text: $options.customName, prompt: Text(verbatim: macName()))
                        .textFieldStyle(.roundedBorder)
                        .help(loc("Leave blank to use the Mac’s computer name."))
                }
                GridRow {
                    Text(loc("Connection"))
                    Picker(loc("Connection"), selection: $options.policy) {
                        ForEach(Policy.allCases, id: \.self) { p in Text(loc(p.rawValue)).tag(p) }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                GridRow {
                    Text(loc("Resolution"))
                    Picker(loc("Resolution"), selection: $options.size) {
                        ForEach(Size.allCases, id: \.self) { size in Text(size.title).tag(size) }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                GridRow {
                    Text(loc("Frame rate"))
                    Picker(loc("Frame rate"), selection: $options.fps) {
                        Text("30 fps").tag(Int32(30))
                        Text("60 fps").tag(Int32(60))
                    }.labelsHidden().pickerStyle(.segmented)
                }
                GridRow {
                    Text(loc("Video"))
                    Toggle(loc("Allow HEVC when available"), isOn: $options.hevc)
                }
            }
            if options.customName.utf8.count > 50 {
                Text(loc("Use 50 bytes or fewer for the receiver name.")).foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text(loc("Prefer USB switches to Wi-Fi when the cable disconnects. A new AirPlay session may require another tap on the iPad."))
                Text(loc("Your iPad chooses the actual resolution and frame rate. Changing the connection or video settings restarts the receiver."))
                Text(loc("Double-click the picture to hide or restore controls."))
            }.font(.callout).foregroundStyle(Color.mist).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Button(engine.enabled ? loc("Turn receiver off") : loc("Start receiver")) {
                    engine.toggle()
                    dismiss()
                }
                Spacer()
                Button(loc("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(loc("Apply")) { loc.choice = selection; engine.apply(options); dismiss() }.keyboardShortcut(.defaultAction).disabled(options.customName.utf8.count > 50)
            }
        }.padding(24).frame(width: 540).onAppear { selection = loc.choice }
    }
}
