import Foundation
import CommonCrypto
import CryptoKit
import Security

/// 天翼云盘网页版上传接口需要的密码学小工具：
/// AES-128-ECB/PKCS7 加密 params、HMAC-SHA1 签名、RSA-PKCS1 包裹临时密钥、MD5。
enum CryptoSupport {

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    static func md5Hex(_ data: Data) -> String {
        hex(Data(Insecure.MD5.hash(data: data)))
    }

    static func md5Base64(_ data: Data) -> String {
        Data(Insecure.MD5.hash(data: data)).base64EncodedString()
    }

    static func hmacSHA1Hex(key: String, text: String) -> String {
        let mac = HMAC<Insecure.SHA1>.authenticationCode(
            for: Data(text.utf8),
            using: SymmetricKey(data: Data(key.utf8))
        )
        return hex(Data(mac))
    }

    static func randomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        for i in 0..<byteCount {
            bytes[i] = UInt8.random(in: 0...255)
        }
        return hex(Data(bytes))
    }

    static func aesECBEncrypt(_ data: Data, key: Data) -> Data? {
        guard !key.isEmpty, key.count == kCCKeySizeAES128 else { return nil }
        let outCapacity = data.count + kCCBlockSizeAES128
        var out = Data(count: outCapacity)
        var outLen: Int = 0
        let status: CCCryptorStatus = out.withUnsafeMutableBytes { outBuf in
            data.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                        keyBuf.baseAddress, key.count,
                        nil,
                        inBuf.baseAddress, data.count,
                        outBuf.baseAddress, outCapacity,
                        &outLen
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(out.prefix(outLen))
    }

    private static func readASN1Length(_ b: [UInt8], _ i: inout Int) -> Int? {
        guard i < b.count else { return nil }
        let first = Int(b[i])
        i += 1
        if first < 0x80 { return first }
        let count = first & 0x7F
        guard count > 0, count <= 4, i + count <= b.count else { return nil }
        var value = 0
        for _ in 0..<count {
            value = (value << 8) | Int(b[i])
            i += 1
        }
        return value
    }

    /// 从 X.509 SubjectPublicKeyInfo DER 取出 PKCS#1 RSAPublicKey（SecKeyCreateWithData 需要）。
    static func extractPKCS1(fromSPKI der: Data) -> Data? {
        let b = [UInt8](der)
        var i = 0
        guard i < b.count, b[i] == 0x30 else { return nil }
        i += 1
        guard let outerLen = readASN1Length(b, &i), i + outerLen <= b.count else { return nil }
        guard i < b.count, b[i] == 0x30 else { return nil } // 下一项是 AlgorithmIdentifier
        i += 1
        guard let algLen = readASN1Length(b, &i), i + algLen <= b.count else { return nil }
        i += algLen
        guard i < b.count, b[i] == 0x03 else { return nil }
        i += 1
        guard let bitLen = readASN1Length(b, &i), bitLen > 1, i + bitLen <= b.count else { return nil }
        guard b[i] == 0x00 else { return nil }
        return Data(b[(i + 1)..<(i + bitLen)])
    }

    /// 从 PKCS#1 RSAPublicKey 里读模数长度，得到 RSA 位数（2048 / 4096 等）。
    private static func rsaKeyBits(pkcs1: Data) -> Int? {
        let b = [UInt8](pkcs1)
        var i = 0
        guard i < b.count, b[i] == 0x30 else { return nil }
        i += 1
        guard let outerLen = readASN1Length(b, &i), i + outerLen <= b.count else { return nil }
        guard i < b.count, b[i] == 0x02 else { return nil }
        i += 1
        guard let modLen = readASN1Length(b, &i), i + modLen <= b.count else { return nil }
        var start = i
        var end = i + modLen
        while start < end && b[start] == 0x00 { start += 1 }
        let bytes = end - start
        guard bytes > 0 else { return nil }
        return bytes * 8
    }

    static func rsaPublicKey(pem: String) -> SecKey? {
        var s = pem.replacingOccurrences(of: "\r", with: "")
        for marker in ["-----BEGIN PUBLIC KEY-----", "-----END PUBLIC KEY-----",
                       "-----BEGIN RSA PUBLIC KEY-----", "-----END RSA PUBLIC KEY-----"] {
            s = s.replacingOccurrences(of: marker, with: "")
        }
        let b64 = s.components(separatedBy: .whitespacesAndNewlines).joined()
        guard let der = Data(base64Encoded: b64) else { return nil }
        var pkcs1 = der
        if let stripped = extractPKCS1(fromSPKI: der) { pkcs1 = stripped }
        let bits = rsaKeyBits(pkcs1: pkcs1)
        var attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic
        ]
        if let bits { attrs[kSecAttrKeySizeInBits as String] = bits }
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, &error) else {
            return nil
        }
        return key
    }

    static func rsaEncryptPKCS1(_ data: Data, publicKey: SecKey) -> Data? {
        var error: Unmanaged<CFError>?
        guard let enc = SecKeyCreateEncryptedData(publicKey, .rsaEncryptionPKCS1,
                                                   data as CFData, &error) else { return nil }
        return enc as Data
    }

    /// 与 Java URLEncoder / JS encodeURIComponent 接近的查询参数编码（文件名用）。
    static func percentEncode(_ text: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.*".utf8)
        var out = ""
        for byte in text.utf8 {
            if allowed.contains(byte) {
                out.append(Character(UnicodeScalar(byte)))
            } else if byte == 0x20 {
                out.append("+")
            } else {
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }

    static func percentDecode(_ text: String) -> String {
        let bytes = Array(text.utf8)
        var out: [UInt8] = []
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x25, i + 2 < bytes.count, // '%'
               let hi = hexValue(bytes[i + 1]), let lo = hexValue(bytes[i + 2]) {
                out.append((hi << 4) | lo)
                i += 3
            } else {
                out.append(b)
                i += 1
            }
        }
        return String(bytes: out, encoding: .utf8) ?? text
    }

    private static func hexValue(_ b: UInt8) -> UInt8? {
        switch b {
        case 48...57: return b - 48
        case 65...70: return b - 55
        case 97...102: return b - 87
        default: return nil
        }
    }
}
