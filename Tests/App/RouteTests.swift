import Foundation
@main struct RouteTests {
    static func main() {
        let usb = Link(name: "en19", index: 7, wifi: false, address: Data([1]))
        let wlan = Link(name: "en2", index: 2, wifi: true, address: Data([2]))
        let all = [wlan, usb]
        precondition(Policy.auto.choose(all) == usb)
        precondition(Policy.auto.choose([wlan], current: usb, streaming: true) == wlan)
        precondition(Policy.auto.choose(all, current: wlan, streaming: true) == wlan)
        precondition(Policy.auto.choose(all, current: wlan, streaming: false) == usb)
        precondition(Policy.usb.choose([wlan]) == nil)
        precondition(Policy.wifi.choose([usb]) == nil)
        precondition(Policy.auto.choose([]) == nil)
        // Unplug with no Wi-Fi available, join Wi-Fi later, then reconnect USB.
        var next = Policy.auto.choose([], current: usb, streaming: true)
        precondition(next == nil)
        next = Policy.auto.choose([wlan], current: next)
        precondition(next == wlan)
        precondition(Policy.auto.choose(all, current: next, streaming: true) == wlan)
        let newAddress = Link(name: wlan.name, index: wlan.index, wifi: true, address: Data([3]))
        precondition(Policy.auto.choose([newAddress], current: next, streaming: true) == newAddress)
        let links = Link.scan()
        print("Route tests passed. Available:", links.map { $0.title + " " + $0.name })
    }
}
