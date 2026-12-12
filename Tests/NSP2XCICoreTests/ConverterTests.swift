import XCTest
import CryptoKit
@testable import NSP2XCICore

final class ConverterTests: XCTestCase {
    private let tmp = FileManager.default.temporaryDirectory

    private func makePFS0(_ files: [(String, Data)]) -> Data {
        var names = Data(); var offs: [UInt32] = []
        for f in files { offs.append(UInt32(names.count)); names.append(Data(f.0.utf8)); names.append(0) }
        var h = Data("PFS0".utf8)
        h.put(UInt32(files.count)); h.put(UInt32(names.count)); h.put(UInt32(0))
        var o: UInt64 = 0
        for (i, f) in files.enumerated() {
            h.put(o); h.put(UInt64(f.1.count)); h.put(offs[i]); h.put(UInt32(0))
            o += UInt64(f.1.count)
        }
        h.append(names)
        for f in files { h.append(f.1) }
        return h
    }

    private func pattern(_ n: Int, seed: UInt8) -> Data {
        Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &+ Int(seed)) })
    }

    private func run(_ files: [(String, Data)]) throws -> Data {
        let id = UUID().uuidString
        let nsp = tmp.appendingPathComponent("\(id).nsp")
        let xci = tmp.appendingPathComponent("\(id).xci")
        try makePFS0(files).write(to: nsp)
        defer { try? FileManager.default.removeItem(at: nsp); try? FileManager.default.removeItem(at: xci) }
        try Converter.convert(input: nsp, output: xci)
        return try Data(contentsOf: xci)
    }

    func testRoundTripStructure() throws {
        let a = pattern(1000, seed: 1)
        let b = pattern(0x300, seed: 7)
        let xci = try run([("a.nca", a), ("game.tik", pattern(50, seed: 3)), ("b.cnmt.nca", b)])

        XCTAssertEqual(xci.subdata(in: 0x100..<0x104), Data("HEAD".utf8))
        XCTAssertEqual(xci.le(0x130, as: UInt64.self), 0xF000)

        let root = 0xF000
        XCTAssertEqual(xci.subdata(in: root..<root + 4), Data("HFS0".utf8))
        XCTAssertEqual(xci.le(root + 4, as: UInt32.self), 3)
        let rootHeaderSize = 0x10 + 3 * 0x40 + Int(xci.le(root + 8, as: UInt32.self))
        XCTAssertEqual(Int(xci.le(0x138, as: UInt64.self)), rootHeaderSize)
        let dataStart = root + rootHeaderSize

        // secure partition = entry 2
        let e = root + 0x10 + 2 * 0x40
        let secOff = Int(xci.le(e, as: UInt64.self))
        let secSize = Int(xci.le(e + 8, as: UInt64.self))
        let sec = dataStart + secOff

        XCTAssertEqual(xci.subdata(in: sec..<sec + 4), Data("HFS0".utf8))
        XCTAssertEqual(xci.le(sec + 4, as: UInt32.self), 2, "ticket must be dropped")
        let secHeaderSize = 0x10 + 2 * 0x40 + Int(xci.le(sec + 8, as: UInt32.self))
        XCTAssertEqual(secSize, secHeaderSize + a.count + b.count)

        // partition hash in root == sha256(secure header)
        let stored = xci.subdata(in: (e + 0x20)..<(e + 0x40))
        XCTAssertEqual(stored, Data(SHA256.hash(data: xci.subdata(in: sec..<sec + secHeaderSize))))

        // file contents survive intact
        let f0 = sec + 0x10
        let off0 = Int(xci.le(f0, as: UInt64.self)), size0 = Int(xci.le(f0 + 8, as: UInt64.self))
        let off1 = Int(xci.le(f0 + 0x40, as: UInt64.self)), size1 = Int(xci.le(f0 + 0x48, as: UInt64.self))
        XCTAssertEqual(xci.subdata(in: sec + secHeaderSize + off0..<sec + secHeaderSize + off0 + size0), a)
        XCTAssertEqual(xci.subdata(in: sec + secHeaderSize + off1..<sec + secHeaderSize + off1 + size1), b)
    }

    func testRejectsNonNSP() throws {
        let url = tmp.appendingPathComponent("\(UUID().uuidString).nsp")
        try Data(repeating: 0xAB, count: 64).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try Converter.convert(input: url, output: url.appendingPathExtension("xci"))) { error in
            guard case ConvertError.invalidNSP = error else { return XCTFail("wrong error: \(error)") }
        }
    }

    func testRejectsNSPWithoutNCAs() throws {
        XCTAssertThrowsError(try run([("only.tik", pattern(20, seed: 1))])) { error in
            guard case ConvertError.noNCAs = error else { return XCTFail("wrong error: \(error)") }
        }
    }
}
