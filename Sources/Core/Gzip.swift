import Foundation

enum GzipError: Error { case notGzip, corrupt }

extension Data {
    /// Unpacks a .gz file (RFC 1952). Apple's `.zlib` algorithm is raw DEFLATE, so the gzip header and trailer are
    /// stepped over here and only the deflate stream is decompressed.
    func gunzipped() throws -> Data {
        let bytes = [UInt8](self)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { throw GzipError.notGzip }
        let flags = bytes[3]
        var i = 10
        if flags & 0x04 != 0 {                       // FEXTRA
            guard i + 2 <= bytes.count else { throw GzipError.corrupt }
            i += 2 + Int(bytes[i]) + Int(bytes[i + 1]) << 8
        }
        if flags & 0x08 != 0 { while i < bytes.count && bytes[i] != 0 { i += 1 }; i += 1 }   // FNAME
        if flags & 0x10 != 0 { while i < bytes.count && bytes[i] != 0 { i += 1 }; i += 1 }   // FCOMMENT
        if flags & 0x02 != 0 { i += 2 }                                                     // FHCRC
        guard i < bytes.count - 8 else { throw GzipError.corrupt }
        let deflate = Data(bytes[i..<(bytes.count - 8)])
        do {
            return try (deflate as NSData).decompressed(using: .zlib) as Data
        } catch {
            throw GzipError.corrupt
        }
    }
}

/// CRC-32 (IEEE 802.3, the one gzip and zip use: reflected polynomial 0xEDB88320, starts and ends inverted).
enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }
    static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for b in raw { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFF_FFFF
    }
}

extension Data {
    /// Packs these bytes as a .gz file (RFC 1952) that any gzip reader opens, a browser's
    /// DecompressionStream("gzip") included. Apple's `.zlib` algorithm makes raw DEFLATE (RFC 1951) only, so the
    /// 10-byte gzip header and the 8-byte trailer (CRC-32 of the original bytes and their length mod 2^32, both
    /// little-endian) are written here around it.
    func gzipped() throws -> Data {
        let deflate: Data
        if isEmpty {
            deflate = Data([0x03, 0x00])                  // an empty final fixed-Huffman block
        } else {
            deflate = try (self as NSData).compressed(using: .zlib) as Data
        }
        // ID1 ID2, CM=8 (deflate), FLG=0, MTIME=0 (none), XFL=0, OS=255 (unknown).
        var out = Data([0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF])
        out.reserveCapacity(deflate.count + 18)
        out.append(deflate)
        let crc = CRC32.checksum(self), size = UInt32(truncatingIfNeeded: count)
        for v in [crc, size] {
            out.append(contentsOf: [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)])
        }
        return out
    }
}

extension Bundle {
    /// A bundled resource read whole, unpacked when it ends in .gz.
    func resourceData(_ name: String) -> Data? {
        guard let url = url(forResource: name, withExtension: nil),
              let raw = try? Data(contentsOf: url) else { return nil }
        return name.hasSuffix(".gz") ? (try? raw.gunzipped()) : raw
    }
}
