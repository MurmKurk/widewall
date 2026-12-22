import CoreGraphics
import Foundation

/// What a monitor says about itself. macOS rounds the size to whole centimetres and then to whole dots per inch,
/// which puts a 32-inch 4K display 8 mm off in height. The first detailed timing has the size in millimetres.
public struct EDID: Equatable, Sendable {
    public var vendor: UInt32
    public var model: UInt32
    public var serial: UInt32
    public var mm: CGSize

    public init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count >= 128, b[0] == 0, b[1] == 255, b[7] == 0, b[54] != 0 || b[55] != 0 else { return nil }
        vendor = UInt32(b[8]) << 8 | UInt32(b[9])
        model = UInt32(b[11]) << 8 | UInt32(b[10])
        serial = (0..<4).reduce(0) { $0 | UInt32(b[12 + $1]) << (8 * UInt32($1)) }
        mm = CGSize(width: Int(b[66]) | Int(b[68] >> 4) << 8, height: Int(b[67]) | Int(b[68] & 15) << 8)
    }
}
