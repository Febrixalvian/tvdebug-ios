import Foundation
import Security

enum ADBKeyError: LocalizedError {
    case generate(String)
    case export
    case sign(String)

    var errorDescription: String? {
        switch self {
        case .generate(let m): return "Gagal membuat kunci ADB: \(m)"
        case .export: return "Gagal membaca kunci publik."
        case .sign(let m): return "Gagal menandatangani token ADB: \(m)"
        }
    }
}

extension Data {
    mutating func appendLE(_ v: UInt32) {
        append(UInt8(v & 0xff))
        append(UInt8((v >> 8) & 0xff))
        append(UInt8((v >> 16) & 0xff))
        append(UInt8((v >> 24) & 0xff))
    }
}

/// Kunci RSA 2048-bit milik aplikasi ini. Disimpan di Keychain supaya TV cukup
/// menyetujui sekali ("Selalu izinkan dari komputer ini").
final class ADBKey {
    static let shared = ADBKey()
    private let tag = Data("com.febri.tvdebug.adbkey".utf8)
    private init() {}

    // MARK: - Private key

    private func load() -> SecKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tag,
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecReturnRef as String: true
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let item else { return nil }
        return (item as! SecKey)
    }

    private func create() throws -> SecKey {
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: tag
            ]
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attrs as CFDictionary, &error) else {
            throw ADBKeyError.generate(error?.takeRetainedValue().localizedDescription ?? "tidak diketahui")
        }
        return key
    }

    private func privateKey() throws -> SecKey {
        if let k = load() { return k }
        return try create()
    }

    // MARK: - Signing

    /// Token dari TV (20 byte) diperlakukan sebagai digest SHA-1 yang sudah jadi.
    func sign(token: Data) throws -> Data {
        let key = try privateKey()
        var error: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(key, .rsaSignatureDigestPKCS1v15SHA1,
                                              token as CFData, &error) else {
            throw ADBKeyError.sign(error?.takeRetainedValue().localizedDescription ?? "tidak diketahui")
        }
        return sig as Data
    }

    // MARK: - Public key (format Android)

    /// Payload untuk AUTH tipe RSAPUBLICKEY: base64(struct RSAPublicKey) + " label" + NUL.
    func androidPublicKeyPayload(label: String) throws -> Data {
        let key = try privateKey()
        guard let pub = SecKeyCopyPublicKey(key) else { throw ADBKeyError.export }
        var error: Unmanaged<CFError>?
        guard let der = SecKeyCopyExternalRepresentation(pub, &error) as Data? else {
            throw ADBKeyError.export
        }
        let (nBE, e) = try Self.parsePKCS1(der)
        guard nBE.count == 256 else { throw ADBKeyError.export }

        // Modulus little-endian, 64 word
        var n = [UInt32](repeating: 0, count: 64)
        for w in 0..<64 {
            var word: UInt32 = 0
            for k in 0..<4 {
                let idx = 255 - (4 * w + k)
                word |= UInt32(nBE[idx]) << UInt32(8 * k)
            }
            n[w] = word
        }

        // n0inv = -(n[0]^-1) mod 2^32
        var inv = n[0]
        for _ in 0..<5 { inv = inv &* (2 &- n[0] &* inv) }
        let n0inv = 0 &- inv

        let rr = Self.rrModN(n)

        var blob = Data()
        blob.appendLE(64)
        blob.appendLE(n0inv)
        n.forEach { blob.appendLE($0) }
        rr.forEach { blob.appendLE($0) }
        blob.appendLE(e)

        var out = Data(blob.base64EncodedString().utf8)
        out.append(contentsOf: Array(" \(label)".utf8))
        out.append(0)
        return out
    }

    // MARK: - Helpers

    private static func parsePKCS1(_ der: Data) throws -> (n: [UInt8], e: UInt32) {
        let b = [UInt8](der)
        var i = 0

        func readLength() throws -> Int {
            guard i < b.count else { throw ADBKeyError.export }
            var l = Int(b[i]); i += 1
            if l & 0x80 != 0 {
                let count = l & 0x7f
                l = 0
                for _ in 0..<count {
                    guard i < b.count else { throw ADBKeyError.export }
                    l = (l << 8) | Int(b[i]); i += 1
                }
            }
            return l
        }

        func readInteger() throws -> [UInt8] {
            guard i < b.count, b[i] == 0x02 else { throw ADBKeyError.export }
            i += 1
            let len = try readLength()
            guard i + len <= b.count else { throw ADBKeyError.export }
            var bytes = Array(b[i..<(i + len)])
            i += len
            while bytes.count > 1 && bytes.first == 0 { bytes.removeFirst() }
            return bytes
        }

        guard i < b.count, b[i] == 0x30 else { throw ADBKeyError.export }
        i += 1
        _ = try readLength()
        let n = try readInteger()
        let eBytes = try readInteger()
        var e: UInt32 = 0
        for byte in eBytes { e = (e << 8) | UInt32(byte) }
        return (n, e)
    }

    /// Hitung (2^2048)^2 mod n = 2^4096 mod n lewat 4096 kali penggandaan modular.
    private static func rrModN(_ n: [UInt32]) -> [UInt32] {
        var x = [UInt32](repeating: 0, count: 64)
        x[0] = 1
        for _ in 0..<4096 {
            var carry: UInt32 = 0
            for i in 0..<64 {
                let v = x[i]
                x[i] = (v << 1) | carry
                carry = v >> 31
            }
            if carry == 1 || greaterOrEqual(x, n) {
                var borrow: UInt64 = 0
                for i in 0..<64 {
                    let diff = UInt64(x[i]) &- UInt64(n[i]) &- borrow
                    x[i] = UInt32(truncatingIfNeeded: diff)
                    borrow = (diff >> 63) & 1
                }
            }
        }
        return x
    }

    private static func greaterOrEqual(_ a: [UInt32], _ b: [UInt32]) -> Bool {
        var i = a.count - 1
        while i >= 0 {
            if a[i] != b[i] { return a[i] > b[i] }
            i -= 1
        }
        return true
    }
}
