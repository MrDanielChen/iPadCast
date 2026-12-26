import Foundation

/// Use the same limits in the editor and when sending a command.
enum OBSSettings {
    static let defaultPort = 4455
    static let ports = 1...65535
    static let offsets = -950...20000
}
