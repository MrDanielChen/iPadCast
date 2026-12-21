import Darwin
import Foundation
import IOKit
import SystemConfiguration

enum Policy: String, CaseIterable {
    case auto = "Prefer USB", usb = "USB only", wifi = "Wi-Fi only"

    func choose(_ links: [Link], current: Link? = nil, streaming: Bool = false) -> Link? {
        let usb = links.first { !$0.wifi }
        let wifi = links.first { $0.wifi }
        switch self {
        case .usb: return usb
        case .wifi: return wifi
        case .auto:
            // Never interrupt a live presentation just because the cable was plugged back in.
            if streaming, let current, links.contains(current) { return current }
            return usb ?? wifi
        }
    }
}

struct Link: Equatable {
    let name: String
    let index: UInt32
    let wifi: Bool
    let address: Data
    var title: String { wifi ? "Wi-Fi" : "USB" }

    // The iPad USB network interface is often absent from SCNetworkService.
    // Walk parents to the actual Apple USB device instead of guessing enN.
    private static func isPad(_ name: String) -> Bool {
        guard let match = IOBSDNameMatching(kIOMainPortDefault, 0, name) else { return false }
        var service = IOServiceGetMatchingService(kIOMainPortDefault, match)
        // The additional Apple device-management link reports DIRECTLINK
        // (0x20000000). It is not the USB Bonjour interface.
        if service != 0, let flags = IORegistryEntryCreateCFProperty(service, "IOInterfaceExtraFlags" as CFString,
            kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber, flags.uint32Value & 0x20000000 != 0 {
            IOObjectRelease(service)
            return false
        }
        while service != IO_OBJECT_NULL {
            if IOObjectConformsTo(service, "IOUSBHostDevice") != 0 {
                defer { IOObjectRelease(service) }
                func value(_ key: String) -> AnyObject? {
                    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
                }
                return (value("idVendor") as? NSNumber)?.intValue == 0x05ac &&
                    (value("USB Product Name") as? String)?.hasPrefix("iPad") == true
            }
            var parent: io_registry_entry_t = 0
            let result = IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent)
            IOObjectRelease(service)
            if result != KERN_SUCCESS { return false }
            service = parent
        }
        return false
    }

    static func scan() -> [Link] {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        let wireless = Set(interfaces.compactMap { thing -> String? in
            guard let type = SCNetworkInterfaceGetInterfaceType(thing),
                  CFEqual(type, kSCNetworkInterfaceTypeIEEE80211) else { return nil }
            return SCNetworkInterfaceGetBSDName(thing) as String?
        })
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [] }
        defer { freeifaddrs(head) }
        var result: [Link] = []
        for entry in sequence(first: head, next: { $0.pointee.ifa_next }) {
            let item = entry.pointee
            guard let sa = item.ifa_addr, item.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING) else { continue }
            let name = String(cString: item.ifa_name)
            let index = if_nametoindex(item.ifa_name)
            guard index != 0, !result.contains(where: { $0.index == index }) else { continue }
            let wifi = wireless.contains(name)
            let address: Data
            if wifi {
                guard sa.pointee.sa_family == AF_INET else { continue }
                var addr = UnsafeRawPointer(sa).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
                guard addr.s_addr != 0, addr.s_addr.bigEndian >> 16 != 0xA9FE else { continue }
                address = Data(bytes: &addr, count: 4)
            } else {
                guard sa.pointee.sa_family == AF_INET6, name.hasPrefix("en") else { continue }
                var addr = UnsafeRawPointer(sa).assumingMemoryBound(to: sockaddr_in6.self).pointee.sin6_addr
                address = Data(bytes: &addr, count: 16)
                guard address[0] == 0xfe, address[1] & 0xc0 == 0x80, isPad(name) else { continue }
            }
            result.append(Link(name: name, index: index, wifi: wifi, address: address))
        }
        return result.sorted { $0.index < $1.index }
    }
}
