import Foundation
import SystemConfiguration

/// The receiver label is independent from its stable identity and from Syphon.
func receiverLabel(_ computer: String?) -> String {
    var name = ""
    // Reserve 13 bytes for the RAOP device identifier and the @ separator.
    for ch in (computer ?? "").trimmingCharacters(in: .whitespacesAndNewlines) {
        if name.utf8.count + ch.utf8.count > 50 { break }
        if !ch.isNewline && !ch.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            name.append(ch)
        }
    }
    return name.isEmpty || name == ".local" ? "iPadCast" : name
}

func displayName(_ custom: String) -> String {
    custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? macName() : receiverLabel(custom)
}

func macName() -> String {
    receiverLabel(SCDynamicStoreCopyComputerName(nil, nil) as String?)
}

/// The upstream library owns the key file. iPadCast records only the opaque
/// identities it reports as registered, never the code or a device name.
final class PairingStore {
    static let shared = PairingStore(directory: FileManager.default.urls(for: .applicationSupportDirectory,
        in: .userDomainMask)[0].appendingPathComponent("iPadCast/Pairing", isDirectory: true))
    let directory: URL
    private var clients = Set<String>()
    private let lock = NSLock()
    private let manager = FileManager.default
    var key: URL { directory.appendingPathComponent("receiver.pem") }
    private var clientsURL: URL { directory.appendingPathComponent("registered.json") }

    init(directory: URL) { self.directory = directory }

    func prepare() throws -> Data {
        try lock.withLock {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let attrs = try manager.attributesOfItem(atPath: directory.path)
            guard attrs[.type] as? FileAttributeType == .typeDirectory,
                  (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else { throw CocoaError(.fileWriteNoPermission) }
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            let address = directory.appendingPathComponent("device.id")
            for file in [address, key, clientsURL] where manager.fileExists(atPath: file.path) {
                guard try manager.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType == .typeRegular else {
                    throw CocoaError(.fileReadNoPermission)
                }
                try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
            if manager.fileExists(atPath: clientsURL.path) {
                clients = try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: clientsURL))
            } else { clients = [] }
            if manager.fileExists(atPath: address.path) {
                let id = try Data(contentsOf: address)
                guard id.count == 6 && (id[0] & 3) == 2 else { throw CocoaError(.fileReadCorruptFile) }
                return id
            }
            var bytes = (0..<6).map { _ in UInt8.random(in: 0...255) }
            bytes[0] = (bytes[0] & 0xfc) | 2
            let id = Data(bytes)
            try save(id, to: address)
            return id
        }
    }

    private func save(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func trusted(_ id: String) -> Bool { lock.withLock { clients.contains(id) } }
    func register(_ id: String) throws {
        try lock.withLock {
            guard !id.isEmpty, id.utf8.count <= 256, !clients.contains(id) else { return }
            let updated = clients.union([id])
            try save(JSONEncoder().encode(updated.sorted()), to: clientsURL)
            clients = updated
        }
    }
}
