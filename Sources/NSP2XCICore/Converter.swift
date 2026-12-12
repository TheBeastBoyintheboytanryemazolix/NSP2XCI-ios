import Foundation
import CryptoKit

public enum ConvertError: LocalizedError {
    case invalidNSP, noNCAs, readFailed

    public var errorDescription: String? {
        switch self {
        case .invalidNSP: return "This doesn't look like a valid NSP (PFS0) file."
        case .noNCAs: return "No .nca files were found inside the NSP."
        case .readFailed: return "Unexpected end of file while reading."
        }
    }
}

/// Container-level NSP (PFS0) -> XCI (HFS0) converter.
/// NCAs are copied verbatim: no decryption, no ticket handling, unsigned card header.
public enum Converter {
    struct PFSEntry { let name: String; let offset: UInt64; let size: UInt64 }
    struct HFSItem { let name: String; let size: UInt64; let hash: Data; let hashedSize: UInt32 }

    static let chunk = 4 * 1024 * 1024
    static let page = 0x200
    static let rootOffset: UInt64 = 0xF000

    // MARK: PFS0 (NSP)

    static func parsePFS0(_ fh: FileHandle) throws -> [PFSEntry] {
        try fh.seek(toOffset: 0)
        guard let head = try fh.read(upToCount: 0x10), head.count == 0x10,
              head.prefix(4) == Data("PFS0".utf8) else { throw ConvertError.invalidNSP }
        let count = Int(head.le(4, as: UInt32.self))
        let strSize = Int(head.le(8, as: UInt32.self))
        guard count > 0, count < 100_000, strSize < 16 * 1024 * 1024 else { throw ConvertError.invalidNSP }
        let tableLen = count * 0x18 + strSize
        guard let table = try fh.read(upToCount: tableLen), table.count == tableLen
        else { throw ConvertError.invalidNSP }
        let dataStart = UInt64(0x10 + tableLen)
        let strBase = count * 0x18
        var out: [PFSEntry] = []
        for i in 0..<count {
            let b = i * 0x18
            let off = table.le(b, as: UInt64.self)
            let size = table.le(b + 8, as: UInt64.self)
            let nameOff = Int(table.le(b + 16, as: UInt32.self))
            var end = strBase + nameOff
            guard end < table.count else { throw ConvertError.invalidNSP }
            let start = end
            while end < table.count, table[table.startIndex + end] != 0 { end += 1 }
            let name = String(decoding: table.subdata(in: (table.startIndex + start)..<(table.startIndex + end)), as: UTF8.self)
            out.append(PFSEntry(name: name, offset: dataStart + off, size: size))
        }
        return out
    }

    // MARK: HFS0

    /// Builds an HFS0 header padded to a multiple of 0x200.
    static func buildHFS0Header(_ items: [HFSItem]) -> Data {
        var names = Data()
        var nameOffsets: [UInt32] = []
        for it in items {
            nameOffsets.append(UInt32(names.count))
            names.append(Data(it.name.utf8)); names.append(0)
        }
        let base = 0x10 + items.count * 0x40
        let total = ((base + names.count + page - 1) / page) * page
        let strSize = total - base
        var h = Data("HFS0".utf8)
        h.put(UInt32(items.count)); h.put(UInt32(strSize)); h.put(UInt32(0))
        var offset: UInt64 = 0
        for (i, it) in items.enumerated() {
            h.put(offset); h.put(it.size)
            h.put(nameOffsets[i]); h.put(it.hashedSize)
            h.put(UInt64(0)); h.append(it.hash)
            offset += it.size
        }
        h.append(names)
        h.pad(to: total)
        return h
    }

    static func sha(_ d: Data) -> Data { Data(SHA256.hash(data: d)) }

    static func romSizeByte(_ total: UInt64) -> UInt8 {
        let gb: UInt64 = 1 << 30
        switch total {
        case ..<(1 * gb): return 0xFA
        case ..<(2 * gb): return 0xF8
        case ..<(4 * gb): return 0xF0
        case ..<(8 * gb): return 0xE0
        case ..<(16 * gb): return 0xE1
        default: return 0xE2
        }
    }

    static func buildCardHeader(total: UInt64, rootHeader: Data) -> Data {
        var h = Data(count: 0x100)                       // signature (left blank)
        h.append(Data("HEAD".utf8))
        h.put(UInt32(0x100))                             // RomAreaStartPage
        h.put(UInt32(0xFFFF_FFFF))                       // BackupAreaStartPage
        h.append(contentsOf: [0x00, romSizeByte(total), 0x00, 0x00]) // kek, rom size, version, flags
        h.put(UInt64(0))                                 // PackageId
        h.put(UInt32(total / UInt64(page)))              // ValidDataEndAddress (pages)
        h.put(UInt32(0))                                 // reserved
        h.append(Data(count: 0x10))                      // IV
        h.put(rootOffset)                                // root HFS0 offset
        h.put(UInt64(rootHeader.count))                  // root HFS0 header size
        h.append(sha(rootHeader))                        // root header hash
        h.append(Data(count: 0x20))                      // initial data hash
        h.pad(to: page)
        return h
    }

    // MARK: Copy + convert

    static func copy(from fh: FileHandle, offset: UInt64, size: UInt64,
                     to out: FileHandle, onBytes: (UInt64) -> Void) throws {
        try fh.seek(toOffset: offset)
        var remaining = size
        while remaining > 0 {
            try Task.checkCancellation()
            try autoreleasepool {
                let n = Int(min(remaining, UInt64(chunk)))
                guard let d = try fh.read(upToCount: n), !d.isEmpty else { throw ConvertError.readFailed }
                try out.write(contentsOf: d)
                remaining -= UInt64(d.count)
                onBytes(UInt64(d.count))
            }
        }
    }

    /// Converts `input` (NSP) to `output` (XCI). `progress` receives 0...1 while NCAs are copied.
    public static func convert(input: URL, output: URL, progress: @escaping (Double) -> Void = { _ in }) throws {
        let fh = try FileHandle(forReadingFrom: input)
        defer { try? fh.close() }

        let ncas = try parsePFS0(fh).filter { $0.name.lowercased().hasSuffix(".nca") }
        guard !ncas.isEmpty else { throw ConvertError.noNCAs }

        // HFS0 convention: hash the first 0x200 bytes of each file
        var items: [HFSItem] = []
        for e in ncas {
            try fh.seek(toOffset: e.offset)
            let n = Int(min(e.size, UInt64(page)))
            guard let d = try fh.read(upToCount: n), d.count == n else { throw ConvertError.readFailed }
            items.append(HFSItem(name: e.name, size: e.size, hash: sha(d), hashedSize: UInt32(n)))
        }

        let secureHeader = buildHFS0Header(items)
        let emptyHeader = buildHFS0Header([])
        let payload = ncas.reduce(UInt64(0)) { $0 + $1.size }
        let secureSize = UInt64(secureHeader.count) + payload

        func part(_ name: String, _ header: Data, _ size: UInt64) -> HFSItem {
            HFSItem(name: name, size: size, hash: sha(header), hashedSize: UInt32(header.count))
        }
        let rootHeader = buildHFS0Header([
            part("update", emptyHeader, UInt64(emptyHeader.count)),
            part("normal", emptyHeader, UInt64(emptyHeader.count)),
            part("secure", secureHeader, secureSize)
        ])

        let total = rootOffset + UInt64(rootHeader.count)
            + UInt64(emptyHeader.count) * 2 + secureSize

        let fm = FileManager.default
        try? fm.removeItem(at: output)
        guard fm.createFile(atPath: output.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let out = try FileHandle(forWritingTo: output)
        defer { try? out.close() }

        try out.write(contentsOf: buildCardHeader(total: total, rootHeader: rootHeader))
        try out.seek(toOffset: 0x1000)
        try out.write(contentsOf: Data(count: 0x200))        // cert area placeholder
        try out.seek(toOffset: rootOffset)
        try out.write(contentsOf: rootHeader)
        try out.write(contentsOf: emptyHeader)
        try out.write(contentsOf: emptyHeader)
        try out.write(contentsOf: secureHeader)

        var done: UInt64 = 0
        for e in ncas {
            try copy(from: fh, offset: e.offset, size: e.size, to: out) { n in
                done += n
                progress(Double(done) / Double(max(payload, 1)))
            }
        }
        progress(1)
    }
}
