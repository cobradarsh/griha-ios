import Foundation

/// Writes a plain .zip (stored, no compression: scans are JPEGs already) one file at a time, so a backup of
/// years of bills never has to sit in memory at once.
final class ZipWriter {
    private let handle: FileHandle
    private var offset: UInt32 = 0
    private var central = Data()
    private var count: UInt16 = 0
    private let stamp: (time: UInt16, date: UInt16)

    init?(url: URL, date: Date = Date()) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let h = try? FileHandle(forWritingTo: url) else { return nil }
        handle = h
        let c = Calendar.india.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let hour: Int = c.hour ?? 0, minute: Int = c.minute ?? 0, second: Int = c.second ?? 0
        let year: Int = max(0, (c.year ?? 1980) - 1980), month: Int = c.month ?? 1, dayOfMonth: Int = c.day ?? 1
        let time: Int = (hour << 11) | (minute << 5) | (second / 2)
        let day: Int = (year << 9) | (month << 5) | dayOfMonth
        stamp = (UInt16(truncatingIfNeeded: time), UInt16(truncatingIfNeeded: day))
    }

    func add(_ name: String, _ data: Data) {
        let nameData = Data(name.utf8)
        let crc = CRC32.checksum(data)
        let size = UInt32(data.count)
        var local = Data()
        local.le32(0x04034b50)
        local.le16(20); local.le16(0x0800); local.le16(0)        // version, flags (UTF-8 names), stored
        local.le16(stamp.time); local.le16(stamp.date)
        local.le32(crc); local.le32(size); local.le32(size)
        local.le16(UInt16(nameData.count)); local.le16(0)
        local.append(nameData)
        handle.write(local)
        handle.write(data)

        var c = Data()
        c.le32(0x02014b50)
        c.le16(20); c.le16(20); c.le16(0x0800); c.le16(0)
        c.le16(stamp.time); c.le16(stamp.date)
        c.le32(crc); c.le32(size); c.le32(size)
        c.le16(UInt16(nameData.count)); c.le16(0); c.le16(0)  // name, extra, comment lengths
        c.le16(0); c.le16(0); c.le32(0)                       // disk, internal, external attributes
        c.le32(offset)
        c.append(nameData)
        central.append(c)

        offset += UInt32(local.count) + size
        count += 1
    }

    func finish() {
        var end = Data()
        end.le32(0x06054b50)
        end.le16(0); end.le16(0)
        end.le16(count); end.le16(count)
        end.le32(UInt32(central.count)); end.le32(offset)
        end.le16(0)
        handle.write(central)
        handle.write(end)
        try? handle.close()
    }
}

enum CRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            for b in buf { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { for s in stride(from: 0, to: 32, by: 8) { append(UInt8((v >> UInt32(s)) & 0xFF)) } }
}
