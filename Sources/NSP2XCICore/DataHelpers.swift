import Foundation

extension Data {
    mutating func put<T: FixedWidthInteger>(_ v: T) {
        var x = v.littleEndian
        Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) }
    }

    mutating func pad(to length: Int, with byte: UInt8 = 0) {
        if count < length { append(Data(repeating: byte, count: length - count)) }
    }

    func le<T: FixedWidthInteger>(_ o: Int, as: T.Type) -> T {
        subdata(in: (startIndex + o)..<(startIndex + o + MemoryLayout<T>.size))
            .withUnsafeBytes { $0.loadUnmaligned(as: T.self) }
    }
}
