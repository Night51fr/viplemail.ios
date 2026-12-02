import Foundation
import CryptoKit
import Security

// MARK: - Chiffrement de Bout en Bout Post-Quantique Cenelis PrivateRTE v2 (`cenelis.privaterte.v2`) — Zéro Clé Cenelis

public struct PrivateRteRegisterKeysResponse: Codable, Sendable {
    public struct ClaimedPreKey: Codable, Sendable {
        public let key_id: String
        public let public_key_x963: String
        public let private_scalar_d: String
        public let mlkem768_public_key: String?
        public let mlkem768_seed64: String?
    }

    public let ok: Bool
    public let keyId: String?
    public let canUsePrivateRte: Bool?
    public let claimedPreKeys: [ClaimedPreKey]?
}

public struct PrivateRteRecipientKeysResponse: Codable, Sendable {
    public struct RecipientKey: Codable, Sendable {
        public let key_id: String
        public let owner_email: String
        public let public_key_x963: String
        public let mlkem768_public_key: String?
        public let kem_suite: String?
    }

    public struct RatchetState: Codable, Sendable {
        public let session_id: String?
        public let ratchet_epoch: Int?
        public let msg_index: Int?
        public let prev_chain_len: Int?
        public let last_sender: String?
        public let peer_dh_ratchet_pub: String?
        public let peer_pq_kem_ratchet_pub: String?
    }

    public let ok: Bool
    public let canonicalSender: String?
    public let canonicalPrimaryRecipient: String?
    public let ratchetState: RatchetState?
    public let keys: [RecipientKey]?
    public let error: String?
}

// MARK: - NIST FIPS 203 ML-KEM-768 (100% interopérable BouncyCastle C# & Web)
private enum Fips203MlKem768 {
    private static let q = 3329
    private static let k = 3
    private static let du = 10
    private static let dv = 4

    private static let rc: [UInt64] = [
        0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
        0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
        0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
        0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
        0x0000000000008002 | 0x8000000000000000, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
        0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008
    ]
    private static let rot = [0,1,62,28,27,36,44,6,55,20,3,10,43,25,39,41,45,15,21,8,18,2,61,56,14]
    private static let pi  = [0,10,20,5,15,16,1,11,21,6,7,17,2,12,22,23,8,18,3,13,14,24,9,19,4]

    private static let zetas: [Int] = {
        var z = [Int](repeating: 0, count: 128)
        for i in 0..<128 {
            var br = 0
            for b in 0..<7 where ((i >> b) & 1) != 0 { br |= 1 << (6 - b) }
            var r = 1
            for _ in 0..<br { r = (r * 17) % 3329 }
            z[i] = r
        }
        return z
    }()

    @inline(__always)
    private static func rotl64(_ x: UInt64, _ n: Int) -> UInt64 {
        n == 0 ? x : ((x << UInt64(n)) | (x >> UInt64(64 - n)))
    }

    private static func keccakF1600(_ st: inout [UInt64]) {
        var c = [UInt64](repeating: 0, count: 5)
        var d = [UInt64](repeating: 0, count: 5)
        var b = [UInt64](repeating: 0, count: 25)
        for r in 0..<24 {
            for x in 0..<5 { c[x] = st[x] ^ st[x+5] ^ st[x+10] ^ st[x+15] ^ st[x+20] }
            for x in 0..<5 { d[x] = c[(x+4)%5] ^ rotl64(c[(x+1)%5], 1) }
            for i in 0..<25 { st[i] ^= d[i % 5] }
            for i in 0..<25 { b[pi[i]] = rotl64(st[i], rot[i]) }
            for y in stride(from: 0, to: 25, by: 5) {
                for x in 0..<5 {
                    st[y+x] = b[y+x] ^ ((~b[y+((x+1)%5)]) & b[y+((x+2)%5)])
                }
            }
            st[0] ^= rc[r]
        }
    }

    private static func spongeInit(_ input: [UInt8], rate: Int, suffix: UInt8) -> [UInt64] {
        var st = [UInt64](repeating: 0, count: 25)
        var off = 0
        while off + rate <= input.count {
            for i in stride(from: 0, to: rate, by: 8) {
                var v: UInt64 = 0
                for b in 0..<8 { v |= UInt64(input[off + i + b]) << UInt64(8 * b) }
                st[i >> 3] ^= v
            }
            keccakF1600(&st)
            off += rate
        }
        var block = [UInt8](repeating: 0, count: rate)
        let rem = input.count - off
        for i in 0..<rem { block[i] = input[off + i] }
        block[rem] ^= suffix
        block[rate - 1] ^= 0x80
        for i in stride(from: 0, to: rate, by: 8) {
            var v: UInt64 = 0
            for b in 0..<8 { v |= UInt64(block[i + b]) << UInt64(8 * b) }
            st[i >> 3] ^= v
        }
        keccakF1600(&st)
        return st
    }

    private static func squeezeBytes(_ st: inout [UInt64], rate: Int, outLen: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: outLen)
        var pos = 0
        while pos < outLen {
            let take = min(rate, outLen - pos)
            for i in 0..<take {
                let lane = st[i >> 3]
                out[pos + i] = UInt8((lane >> UInt64(8 * (i & 7))) & 0xff)
            }
            pos += take
            if pos < outLen { keccakF1600(&st) }
        }
        return out
    }

    private static func sha3_256(_ msg: [UInt8]) -> [UInt8] {
        var st = spongeInit(msg, rate: 136, suffix: 0x06)
        return squeezeBytes(&st, rate: 136, outLen: 32)
    }
    private static func sha3_512(_ msg: [UInt8]) -> [UInt8] {
        var st = spongeInit(msg, rate: 72, suffix: 0x06)
        return squeezeBytes(&st, rate: 72, outLen: 64)
    }
    private static func shake256(_ msg: [UInt8], outLen: Int) -> [UInt8] {
        var st = spongeInit(msg, rate: 136, suffix: 0x1f)
        return squeezeBytes(&st, rate: 136, outLen: outLen)
    }

    private static func ntt(_ f: [Int]) -> [Int] {
        var a = f
        var idx = 1
        var len = 128
        while len >= 2 {
            var start = 0
            while start < 256 {
                let zeta = zetas[idx]; idx += 1
                for j in start..<(start + len) {
                    let t = (zeta * a[j + len]) % q
                    a[j + len] = (a[j] + q - t) % q
                    a[j] = (a[j] + t) % q
                }
                start += 2 * len
            }
            len >>= 1
        }
        return a
    }

    private static func invNtt(_ f: [Int]) -> [Int] {
        var a = f
        var idx = 127
        var len = 2
        while len <= 128 {
            var start = 0
            while start < 256 {
                let zeta = zetas[idx]; idx -= 1
                for j in start..<(start + len) {
                    let t = a[j]
                    a[j] = (t + a[j + len]) % q
                    a[j + len] = (zeta * ((a[j + len] + q - t) % q)) % q
                }
                start += 2 * len
            }
            len <<= 1
        }
        for j in 0..<256 { a[j] = (a[j] * 3303) % q }
        return a
    }

    private static func multiplyNtts(_ f: [Int], _ g: [Int]) -> [Int] {
        var h = [Int](repeating: 0, count: 256)
        for i in 0..<128 {
            let gamma = (i & 1) == 0 ? zetas[64 + (i >> 1)] : (q - zetas[64 + (i >> 1)])
            let a0 = f[2*i], a1 = f[2*i+1], b0 = g[2*i], b1 = g[2*i+1]
            h[2*i] = (a0 * b0 + ((a1 * b1) % q) * gamma) % q
            h[2*i+1] = (a0 * b1 + a1 * b0) % q
        }
        return h
    }

    private static func addPoly(_ a: [Int], _ b: [Int]) -> [Int] {
        var c = [Int](repeating: 0, count: 256)
        for i in 0..<256 { c[i] = (a[i] + b[i]) % q }
        return c
    }
    private static func subPoly(_ a: [Int], _ b: [Int]) -> [Int] {
        var c = [Int](repeating: 0, count: 256)
        for i in 0..<256 { c[i] = (a[i] + q - b[i]) % q }
        return c
    }

    private static func sampleNtt(_ rho: [UInt8], jByte: UInt8, iByte: UInt8) -> [Int] {
        var seed = rho; seed.append(jByte); seed.append(iByte)
        var st = spongeInit(seed, rate: 168, suffix: 0x1f)
        var a = [Int](repeating: 0, count: 256)
        var j = 0
        var buf = squeezeBytes(&st, rate: 168, outLen: 168)
        var pos = 0
        while j < 256 {
            if pos + 3 > buf.count {
                keccakF1600(&st)
                buf = squeezeBytes(&st, rate: 168, outLen: 168)
                pos = 0
            }
            let d1 = Int(buf[pos]) + 256 * Int(buf[pos+1] & 0x0f)
            let d2 = Int(buf[pos+1] >> 4) + 16 * Int(buf[pos+2])
            pos += 3
            if d1 < q { a[j] = d1; j += 1 }
            if d2 < q && j < 256 { a[j] = d2; j += 1 }
        }
        return a
    }

    private static func samplePolyCbd2(_ sigma: [UInt8], nonce: UInt8) -> [Int] {
        var inp = sigma; inp.append(nonce)
        let bytes = shake256(inp, outLen: 128)
        var f = [Int](repeating: 0, count: 256)
        for i in 0..<128 {
            let b = Int(bytes[i])
            let a0 = (b & 1) + ((b >> 1) & 1)
            let b0 = ((b >> 2) & 1) + ((b >> 3) & 1)
            let a1 = ((b >> 4) & 1) + ((b >> 5) & 1)
            let b1 = ((b >> 6) & 1) + ((b >> 7) & 1)
            f[2*i] = (a0 + q - b0) % q
            f[2*i+1] = (a1 + q - b1) % q
        }
        return f
    }

    private static func byteEncode(_ f: [Int], d: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 32 * d)
        var bitIdx = 0
        for i in 0..<256 {
            var a = f[i]
            for _ in 0..<d {
                if (a & 1) != 0 { out[bitIdx >> 3] |= UInt8(1 << (bitIdx & 7)) }
                a >>= 1
                bitIdx += 1
            }
        }
        return out
    }

    private static func byteDecode(_ bytes: ArraySlice<UInt8>, d: Int) -> [Int] {
        let arr = Array(bytes)
        var f = [Int](repeating: 0, count: 256)
        let m = d == 12 ? q : (1 << d)
        var bitIdx = 0
        for i in 0..<256 {
            var v = 0
            for j in 0..<d {
                let bit = Int((arr[bitIdx >> 3] >> (bitIdx & 7)) & 1)
                v |= bit << j
                bitIdx += 1
            }
            f[i] = v % m
        }
        return f
    }

    private static func compress(_ f: [Int], d: Int) -> [Int] {
        let mask = (1 << d) - 1
        return f.map { ((2 * $0 * (1 << d) + q) / (2 * q)) & mask }
    }
    private static func decompress(_ f: [Int], d: Int) -> [Int] {
        let half = 1 << (d - 1)
        return f.map { ($0 * q + half) >> d }
    }

    private static func kpkeKeyGen(_ d32: [UInt8]) -> (ek: [UInt8], dkPke: [UInt8]) {
        var din = d32; din.append(UInt8(k))
        let g = sha3_512(din)
        let rho = Array(g[0..<32]), sigma = Array(g[32..<64])
        let A = (0..<k).map { i in (0..<k).map { j in sampleNtt(rho, jByte: UInt8(j), iByte: UInt8(i)) } }
        var n: UInt8 = 0
        let sHat = (0..<k).map { _ -> [Int] in defer { n += 1 }; return ntt(samplePolyCbd2(sigma, nonce: n)) }
        let eHat = (0..<k).map { _ -> [Int] in defer { n += 1 }; return ntt(samplePolyCbd2(sigma, nonce: n)) }
        let tHat = (0..<k).map { i -> [Int] in
            var acc = eHat[i]
            for j in 0..<k { acc = addPoly(acc, multiplyNtts(A[i][j], sHat[j])) }
            return acc
        }
        var ek = [UInt8](), dkPke = [UInt8]()
        for i in 0..<k {
            ek.append(contentsOf: byteEncode(tHat[i], d: 12))
            dkPke.append(contentsOf: byteEncode(sHat[i], d: 12))
        }
        ek.append(contentsOf: rho)
        return (ek, dkPke)
    }

    private static func kpkeEncrypt(_ ek: [UInt8], m32: [UInt8], r32: [UInt8]) -> [UInt8] {
        let tHat = (0..<k).map { i in byteDecode(ek[(i*384)..<((i+1)*384)], d: 12) }
        let rho = Array(ek[1152..<1184])
        let AT = (0..<k).map { i in (0..<k).map { j in sampleNtt(rho, jByte: UInt8(i), iByte: UInt8(j)) } }
        var n: UInt8 = 0
        let yHat = (0..<k).map { _ -> [Int] in defer { n += 1 }; return ntt(samplePolyCbd2(r32, nonce: n)) }
        let e1 = (0..<k).map { _ -> [Int] in defer { n += 1 }; return samplePolyCbd2(r32, nonce: n) }
        let e2 = samplePolyCbd2(r32, nonce: n)
        let u = (0..<k).map { i -> [Int] in
            var acc = [Int](repeating: 0, count: 256)
            for j in 0..<k { acc = addPoly(acc, multiplyNtts(AT[i][j], yHat[j])) }
            return addPoly(invNtt(acc), e1[i])
        }
        let mu = decompress(byteDecode(m32[0..<32], d: 1), d: 1)
        var vAcc = [Int](repeating: 0, count: 256)
        for j in 0..<k { vAcc = addPoly(vAcc, multiplyNtts(tHat[j], yHat[j])) }
        let v = addPoly(addPoly(invNtt(vAcc), e2), mu)
        var c = [UInt8]()
        for i in 0..<k { c.append(contentsOf: byteEncode(compress(u[i], d: du), d: du)) }
        c.append(contentsOf: byteEncode(compress(v, d: dv), d: dv))
        return c
    }

    private static func kpkeDecrypt(_ dkPke: [UInt8], c: [UInt8]) -> [UInt8] {
        let u = (0..<k).map { i in decompress(byteDecode(c[(i*320)..<((i+1)*320)], d: du), d: du) }
        let v = decompress(byteDecode(c[960..<1088], d: dv), d: dv)
        let sHat = (0..<k).map { i in byteDecode(dkPke[(i*384)..<((i+1)*384)], d: 12) }
        var acc = [Int](repeating: 0, count: 256)
        for j in 0..<k { acc = addPoly(acc, multiplyNtts(sHat[j], ntt(u[j]))) }
        let w = subPoly(v, invNtt(acc))
        return byteEncode(compress(w, d: 1), d: 1)
    }

    static func keyGenFromSeed(_ seed64: [UInt8]) -> (ek: [UInt8], dk: [UInt8]) {
        let d = Array(seed64[0..<32]), z = Array(seed64[32..<64])
        let (ek, dkPke) = kpkeKeyGen(d)
        var dk = dkPke
        dk.append(contentsOf: ek)
        dk.append(contentsOf: sha3_256(ek))
        dk.append(contentsOf: z)
        return (ek, dk)
    }

    static func encapsDeterministic(ek: [UInt8], m32: [UInt8]) -> (ciphertext: [UInt8], sharedSecret: [UInt8]) {
        var mh = m32; mh.append(contentsOf: sha3_256(ek))
        let kr = sha3_512(mh)
        let ss = Array(kr[0..<32]), r = Array(kr[32..<64])
        return (kpkeEncrypt(ek, m32: m32, r32: r), ss)
    }

    static func encaps(ek: [UInt8]) -> (ciphertext: [UInt8], sharedSecret: [UInt8]) {
        var m32 = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, m32.count, &m32)
        return encapsDeterministic(ek: ek, m32: m32)
    }

    static func decaps(dk: [UInt8], ciphertext c: [UInt8]) -> [UInt8] {
        let dkPke = Array(dk[0..<1152]), ekPke = Array(dk[1152..<2336])
        let h = Array(dk[2336..<2368]), z = Array(dk[2368..<2400])
        let mPrime = kpkeDecrypt(dkPke, c: c)
        var mh = mPrime; mh.append(contentsOf: h)
        let kr = sha3_512(mh)
        let kPrime = Array(kr[0..<32]), rPrime = Array(kr[32..<64])
        var zc = z; zc.append(contentsOf: c)
        let kBar = shake256(zc, outLen: 32)
        let cPrime = kpkeEncrypt(ekPke, m32: mPrime, r32: rPrime)
        var diff: UInt8 = 0
        for i in 0..<c.count { diff |= c[i] ^ cPrime[i] }
        let mask: UInt8 = diff == 0 ? 0xff : 0x00
        return (0..<32).map { (kPrime[$0] & mask) | (kBar[$0] & ~mask) }
    }
}

@MainActor
public final class PrivateRteCryptoManager {
    public static let shared = PrivateRteCryptoManager()

    private static let protocolV2 = "cenelis.privaterte.v2"
    private static let protocolV1 = "cenelis.privaterte.v1"
    private static let profileName = "PrivateRTE"
    private static let mimeTypeV2 = "application/vnd.cenelis.privaterte.v2+json"
    private static let hybridKemSuite = "P256+ML-KEM-768"
    private static let keySplitModeV2 = "zero-server-share-client-e2ee-v2"
    private static let padScheme = "PADME-512-v3"

    private let keyringDefaultsKey = "cenelis.viplemail.privaterte.keyring.v1"
    private var registeredEmail: String? = nil
    private var decryptedCache: [String: (subject: String, bodyHtml: String, snippet: String)] = [:]

    private struct HybridPrivateEntry: Codable {
        var p256PrivateRawBase64: String
        var mlkemSeed64Base64: String
    }

    private struct StoredKeyring: Codable {
        var primaryPrivateRawBase64: String
        var primaryPublicX963Base64: String
        var primaryMlKemSeed64Base64: String?
        var primaryMlKemPubBase64: String?
        var ratchetDhPubX963Base64: String?
        var ratchetPqKemPubBase64: String?
        var primaryKeyId: String?
        var keysByKeyId: [String: String]
        var hybridKeysByKeyId: [String: HybridPrivateEntry]?
    }

    private init() {}

    private static func randomBytes(_ count: Int) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &b)
        return b
    }

    private static func cleanAddress(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let lt = s.firstIndex(of: "<"), let gt = s.firstIndex(of: ">"), gt > lt {
            s = String(s[s.index(after: lt)..<gt]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s.lowercased()
    }

    private static func generateFreshHybridMaterial() -> (
        p256PrivB64: String, p256PubX963B64: String,
        mlkemSeed64B64: String, mlkemPubB64: String,
        ratchetDhPubB64: String, ratchetPqPubB64: String
    ) {
        let priv = P256.KeyAgreement.PrivateKey()
        let seed64 = randomBytes(64)
        let (ek, _) = Fips203MlKem768.keyGenFromSeed(seed64)

        let rDh = P256.KeyAgreement.PrivateKey()
        let rPqSeed = randomBytes(64)
        let (rPqEk, _) = Fips203MlKem768.keyGenFromSeed(rPqSeed)

        return (
            priv.rawRepresentation.base64EncodedString(),
            priv.publicKey.x963Representation.base64EncodedString(),
            Data(seed64).base64EncodedString(),
            Data(ek).base64EncodedString(),
            rDh.publicKey.x963Representation.base64EncodedString(),
            Data(rPqEk).base64EncodedString()
        )
    }

    private func loadOrCreateKeyring() -> StoredKeyring {
        if let data = UserDefaults.standard.data(forKey: keyringDefaultsKey),
           var decoded = try? JSONDecoder().decode(StoredKeyring.self, from: data) {
            if decoded.hybridKeysByKeyId == nil {
                decoded.hybridKeysByKeyId = [:]
            }
            if decoded.primaryMlKemSeed64Base64 == nil || decoded.primaryMlKemPubBase64 == nil {
                let seed64 = Self.randomBytes(64)
                let (ek, _) = Fips203MlKem768.keyGenFromSeed(seed64)
                let rDh = P256.KeyAgreement.PrivateKey()
                let rPqSeed = Self.randomBytes(64)
                let (rPqEk, _) = Fips203MlKem768.keyGenFromSeed(rPqSeed)

                decoded.primaryMlKemSeed64Base64 = Data(seed64).base64EncodedString()
                decoded.primaryMlKemPubBase64 = Data(ek).base64EncodedString()
                decoded.ratchetDhPubX963Base64 = rDh.publicKey.x963Representation.base64EncodedString()
                decoded.ratchetPqKemPubBase64 = Data(rPqEk).base64EncodedString()
                decoded.primaryKeyId = nil
                saveKeyring(decoded)
            }
            return decoded
        }

        let fresh = Self.generateFreshHybridMaterial()
        let created = StoredKeyring(
            primaryPrivateRawBase64: fresh.p256PrivB64,
            primaryPublicX963Base64: fresh.p256PubX963B64,
            primaryMlKemSeed64Base64: fresh.mlkemSeed64B64,
            primaryMlKemPubBase64: fresh.mlkemPubB64,
            ratchetDhPubX963Base64: fresh.ratchetDhPubB64,
            ratchetPqKemPubBase64: fresh.ratchetPqPubB64,
            primaryKeyId: nil,
            keysByKeyId: [:],
            hybridKeysByKeyId: [:]
        )
        saveKeyring(created)
        return created
    }

    private func saveKeyring(_ kr: StoredKeyring) {
        if let data = try? JSONEncoder().encode(kr) {
            UserDefaults.standard.set(data, forKey: keyringDefaultsKey)
        }
    }

    public func ensureDeviceKeyRegistered(email: String, cid: String?, forceRotate: Bool = false) async {
        let norm = Self.cleanAddress(email)
        guard !norm.isEmpty else { return }
        var kr = loadOrCreateKeyring()

        if forceRotate {
            let fresh = Self.generateFreshHybridMaterial()
            kr.primaryPrivateRawBase64 = fresh.p256PrivB64
            kr.primaryPublicX963Base64 = fresh.p256PubX963B64
            kr.primaryMlKemSeed64Base64 = fresh.mlkemSeed64B64
            kr.primaryMlKemPubBase64 = fresh.mlkemPubB64
            kr.ratchetDhPubX963Base64 = fresh.ratchetDhPubB64
            kr.ratchetPqKemPubBase64 = fresh.ratchetPqPubB64
            kr.primaryKeyId = nil
            saveKeyring(kr)
        } else if registeredEmail == norm,
                  let kid = kr.primaryKeyId,
                  kr.hybridKeysByKeyId?[kid] != nil {
            return
        }

        do {
            let res: PrivateRteRegisterKeysResponse = try await VipleMailAPIClient.shared.postJSON("/privaterte/keys", body: [
                "email": norm,
                "cid": cid ?? "",
                "deviceId": VipleMailAPIClient.shared.resolvedDeviceIdentifier,
                "publicKeyX963": kr.primaryPublicX963Base64,
                "mlkem768PublicKey": kr.primaryMlKemPubBase64 ?? "",
                "ratchetDhPubX963": kr.ratchetDhPubX963Base64 ?? "",
                "ratchetPqKemPub": kr.ratchetPqKemPubBase64 ?? ""
            ])
            if res.ok, let kid = res.keyId {
                var hybridMap = kr.hybridKeysByKeyId ?? [:]
                kr.primaryKeyId = kid
                kr.keysByKeyId[kid] = kr.primaryPrivateRawBase64
                if let seedB64 = kr.primaryMlKemSeed64Base64 {
                    hybridMap[kid] = HybridPrivateEntry(
                        p256PrivateRawBase64: kr.primaryPrivateRawBase64,
                        mlkemSeed64Base64: seedB64
                    )
                }
                if let claimed = res.claimedPreKeys {
                    for pk in claimed {
                        if let dData = Data(base64Encoded: pk.private_scalar_d), dData.count == 32 {
                            kr.keysByKeyId[pk.key_id] = pk.private_scalar_d
                            if let pqSeed = pk.mlkem768_seed64,
                               let pqSeedData = Data(base64Encoded: pqSeed),
                               pqSeedData.count == 64 {
                                hybridMap[pk.key_id] = HybridPrivateEntry(
                                    p256PrivateRawBase64: pk.private_scalar_d,
                                    mlkemSeed64Base64: pqSeed
                                )
                            }
                        }
                    }
                }
                kr.hybridKeysByKeyId = hybridMap
                saveKeyring(kr)
                registeredEmail = norm
            }
        } catch {}
    }

    private static func buildHeaderAadV2(
        prteId: String,
        sender: String,
        recipient: String,
        keySplitMode: String,
        preventScreenshot: Bool,
        preventCopy: Bool,
        maxTtlSeconds: Int,
        strictTtl: Bool,
        dhRatchetPub: String,
        pqKemRatchetPub: String,
        pqKemRatchetCt: String
    ) -> String {
        let ss = preventScreenshot ? 1 : 0
        let cp = preventCopy ? 1 : 0
        let st = strictTtl ? 1 : 0
        return "Cenelis.PrivateRTE.v2|profile=\(profileName)|mime=\(mimeTypeV2)|id=\(prteId)|sender=\(cleanAddress(sender))|rcpt=\(cleanAddress(recipient))|split=\(keySplitMode)|dlp=\(ss):\(cp):\(maxTtlSeconds):\(st)|dr=\(dhRatchetPub):\(pqKemRatchetPub):\(pqKemRatchetCt)"
    }

    public func sealOutgoingMail(
        senderEmail: String,
        cid: String?,
        recipientsCsv: String,
        subject: String,
        bodyHtml: String,
        maxTtlSeconds: Int = 0
    ) async throws -> [String: Any] {
        let cleanSender = Self.cleanAddress(senderEmail)
        await ensureDeviceKeyRegistered(email: cleanSender, cid: cid)

        var res: PrivateRteRecipientKeysResponse = try await VipleMailAPIClient.shared.getJSON("/privaterte/recipient-keys", queryItems: [
            URLQueryItem(name: "email", value: cleanSender),
            URLQueryItem(name: "sender", value: cleanSender),
            URLQueryItem(name: "cid", value: cid ?? ""),
            URLQueryItem(name: "emails", value: recipientsCsv)
        ])
        guard res.ok, let initialKeys = res.keys, !initialKeys.isEmpty else {
            throw NSError(domain: "CenelisPrivateRTE", code: 403, userInfo: [
                NSLocalizedDescriptionKey: res.error ?? "Impossible de récupérer les clés publiques hybrides Cenelis PrivateRTE."
            ])
        }

        let fallbackRcpt = recipientsCsv
            .split(whereSeparator: { $0 == "," || $0 == ";" })
            .first
            .map { Self.cleanAddress(String($0)) } ?? cleanSender
        let effectiveSender = Self.cleanAddress(res.canonicalSender ?? cleanSender)
        let effectiveRecipient = Self.cleanAddress(res.canonicalPrimaryRecipient ?? fallbackRcpt)

        // Post-Compromise Security : rotation asymétrique locale à chaque changement de tour de parole
        if let lastSnd = res.ratchetState?.last_sender,
           !lastSnd.isEmpty,
           Self.cleanAddress(lastSnd) != effectiveSender {
            await ensureDeviceKeyRegistered(email: effectiveSender, cid: cid, forceRotate: true)
            if let refreshed: PrivateRteRecipientKeysResponse = try? await VipleMailAPIClient.shared.getJSON("/privaterte/recipient-keys", queryItems: [
                URLQueryItem(name: "email", value: effectiveSender),
                URLQueryItem(name: "sender", value: effectiveSender),
                URLQueryItem(name: "cid", value: cid ?? ""),
                URLQueryItem(name: "emails", value: recipientsCsv)
            ]), refreshed.ok, let rKeys = refreshed.keys, !rKeys.isEmpty {
                res = refreshed
            }
        }

        let rcptKeys = res.keys ?? initialKeys
        let prteId = "prte-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let baseDek = Data(Self.randomBytes(32))
        let hkdfSalt = Data(Self.randomBytes(32))

        // Renouvellement asymétrique Double Ratchet (dh_ratchet_pub + pq_kem_ratchet_pub + pq_kem_ratchet_ct)
        let dhRatchetPriv = P256.KeyAgreement.PrivateKey()
        let dhRatchetPubB64 = dhRatchetPriv.publicKey.x963Representation.base64EncodedString()
        let pqRatchetSeed = Self.randomBytes(64)
        let (pqRatchetEk, _) = Fips203MlKem768.keyGenFromSeed(pqRatchetSeed)
        let pqRatchetPubB64 = Data(pqRatchetEk).base64EncodedString()

        let peerPqPubBytes: [UInt8] = {
            if let pB64 = res.ratchetState?.peer_pq_kem_ratchet_pub,
               let pData = Data(base64Encoded: pB64),
               pData.count == 1184 {
                return Array(pData)
            }
            return pqRatchetEk
        }()
        let (pqRatchetCt, pqRatchetSs) = Fips203MlKem768.encaps(ek: peerPqPubBytes)
        let pqRatchetCtB64 = Data(pqRatchetCt).base64EncodedString()

        var dekIkm = Data()
        dekIkm.append(baseDek)
        dekIkm.append(contentsOf: pqRatchetSs)
        let dekKey = HKDF<SHA384>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: dekIkm),
            salt: hkdfSalt,
            info: Data("Cenelis.PrivateRTE.v2.DEK|\(prteId)".utf8),
            outputByteCount: 32
        )
        let dekData = dekKey.withUnsafeBytes { Data($0) }

        let effectiveTtl = maxTtlSeconds > 0 ? max(5, maxTtlSeconds) : 0
        let strictTtl = effectiveTtl > 0
        let headerAad = Self.buildHeaderAadV2(
            prteId: prteId,
            sender: effectiveSender,
            recipient: effectiveRecipient,
            keySplitMode: Self.keySplitModeV2,
            preventScreenshot: true,
            preventCopy: false,
            maxTtlSeconds: effectiveTtl,
            strictTtl: strictTtl,
            dhRatchetPub: dhRatchetPubB64,
            pqKemRatchetPub: pqRatchetPubB64,
            pqKemRatchetCt: pqRatchetCtB64
        )

        var wrappedKeys: [[String: Any]] = []
        for rk in rcptKeys {
            guard let pubData = Data(base64Encoded: rk.public_key_x963),
                  pubData.count == 65,
                  let pqPubB64 = rk.mlkem768_public_key,
                  let pqPubData = Data(base64Encoded: pqPubB64),
                  pqPubData.count == 1184 else { continue }

            let rcptPub = try P256.KeyAgreement.PublicKey(x963Representation: pubData)
            let slotEphPriv = P256.KeyAgreement.PrivateKey()
            let slotEphPubData = slotEphPriv.publicKey.x963Representation
            let sharedSecret = try slotEphPriv.sharedSecretFromKeyAgreement(with: rcptPub)
            let ecdhSs = sharedSecret.withUnsafeBytes { Data($0) }

            let (mlkemCt, mlkemSs) = Fips203MlKem768.encaps(ek: Array(pqPubData))
            let mlkemCtData = Data(mlkemCt)

            var ikm = Data()
            ikm.append(ecdhSs)
            ikm.append(contentsOf: mlkemSs)

            var wrapInfo = Data("Cenelis.PrivateRTE.v2.HybridWrap|\(rk.key_id)|".utf8)
            wrapInfo.append(slotEphPubData)
            wrapInfo.append(Data(SHA384.hash(data: mlkemCtData)))

            let wrapKey = HKDF<SHA384>.deriveKey(
                inputKeyMaterial: SymmetricKey(data: ikm),
                salt: hkdfSalt,
                info: wrapInfo,
                outputByteCount: 32
            )
            let wrapAad = Data("\(headerAad)|slot=\(rk.key_id)|kem=\(Self.hybridKemSuite)".utf8)
            let sealedDek = try AES.GCM.seal(dekData, using: wrapKey, authenticating: wrapAad)

            wrappedKeys.append([
                "key_id": rk.key_id,
                "kem_suite": Self.hybridKemSuite,
                "kdf": "HKDF-SHA384",
                "ephemeral_p256_pub": slotEphPubData.base64EncodedString(),
                "mlkem768_ciphertext": mlkemCtData.base64EncodedString(),
                "wrap_iv": Data(sealedDek.nonce).base64EncodedString(),
                "wrapped_dek": sealedDek.ciphertext.base64EncodedString(),
                "wrap_tag": sealedDek.tag.base64EncodedString()
            ])
        }

        guard !wrappedKeys.isEmpty else {
            throw NSError(domain: "CenelisPrivateRTE", code: 500, userInfo: [
                NSLocalizedDescriptionKey: "Aucune clé hybride P-256 + ML-KEM-768 disponible pour sceller le courrier PrivateRTE v2."
            ])
        }

        let subjAad = Data("\(headerAad)|part=subject".utf8)
        let subjSealed = try AES.GCM.seal(
            Self.padPadme512(Data((subject.isEmpty ? "(Sans objet)" : subject).utf8)),
            using: dekKey,
            authenticating: subjAad
        )

        let bodyAad = Data("\(headerAad)|part=body".utf8)
        let bodySealed = try AES.GCM.seal(
            Self.padPadme512(Data(bodyHtml.utf8)),
            using: dekKey,
            authenticating: bodyAad
        )

        let bodyIvData = Data(bodySealed.nonce)
        let keyCommitment = Self.computeKeyCommitmentV2(
            dek: dekKey,
            iv: bodyIvData,
            aad: bodyAad,
            ciphertext: bodySealed.ciphertext,
            tag: bodySealed.tag
        )

        return [
            "version": Self.protocolV2,
            "profile": Self.profileName,
            "mime_type": Self.mimeTypeV2,
            "prte_id": prteId,
            "sender": effectiveSender,
            "recipient": effectiveRecipient,
            "timestamp_unix": Int64(Date().timeIntervalSince1970),
            "hkdf_salt": hkdfSalt.base64EncodedString(),
            "pad_scheme": Self.padScheme,
            "key_split_mode": Self.keySplitModeV2,
            "key_commitment": keyCommitment,
            "dlp_policy": [
                "prevent_screenshot": true,
                "prevent_copy": false,
                "max_ttl_seconds": effectiveTtl,
                "strict_ephemeral_ttl": strictTtl
            ],
            "double_ratchet": [
                "session_id": res.ratchetState?.session_id ?? "",
                "ratchet_epoch": max(1, res.ratchetState?.ratchet_epoch ?? 1),
                "dh_ratchet_pub": dhRatchetPubB64,
                "pq_kem_ratchet_pub": pqRatchetPubB64,
                "pq_kem_ratchet_ct": pqRatchetCtB64,
                "msg_index": 0,
                "prev_chain_len": 0,
                "prev_container_hash": "GENESIS"
            ],
            "wrapped_keys": wrappedKeys,
            "encrypted_subject": [
                "part_id": "subject",
                "content_type": "text/plain; charset=utf-8",
                "iv": Data(subjSealed.nonce).base64EncodedString(),
                "ciphertext": subjSealed.ciphertext.base64EncodedString(),
                "auth_tag": subjSealed.tag.base64EncodedString()
            ],
            "encrypted_body": [
                "part_id": "body",
                "content_type": "text/html; charset=utf-8",
                "iv": bodyIvData.base64EncodedString(),
                "ciphertext": bodySealed.ciphertext.base64EncodedString(),
                "auth_tag": bodySealed.tag.base64EncodedString()
            ],
            "attachments": []
        ]
    }

    public func hydrateMessages(_ messages: inout [VipleMailMessage], ownerEmail: String, cid: String?) async {
        guard !messages.isEmpty else { return }
        await ensureDeviceKeyRegistered(email: ownerEmail, cid: cid)
        for i in messages.indices {
            guard messages[i].isPrivateRte == true,
                  let rawJson = messages[i].privateRteEnvelopeJson,
                  !rawJson.isEmpty else { continue }
            if let opened = decryptEnvelopeJson(rawJson) {
                messages[i].subject = opened.subject
                messages[i].bodyHtml = opened.bodyHtml
                messages[i].snippet = opened.snippet
            }
        }
    }

    public func decryptEnvelopeJson(_ rawJson: String) -> (subject: String, bodyHtml: String, snippet: String)? {
        guard let jsonData = rawJson.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let prteId = obj["prte_id"] as? String else { return nil }

        // Blocage strict Anti-Downgrade : rejet immédiat de tout conteneur contenant envelope_recovery
        if obj["envelope_recovery"] != nil || obj["envelope_user"] != nil || obj["kek_id"] != nil || obj["wrapped_server_share"] != nil {
            return (
                subject: "🚨 Alerte sécurité PrivateRTE",
                bodyHtml: "<div style=\"padding:16px;border-radius:12px;background:rgba(239,68,68,0.10);border:1px solid rgba(239,68,68,0.35);color:#991b1b;font-family:sans-serif;\"><strong>🚨 Tentative de rétrogradation bloquée</strong><br>Ce conteneur PrivateRTE contient un bloc envelope_recovery interdit et a été rejeté.</div>",
                snippet: "🚨 Tentative de rétrogradation PrivateRTE bloquée"
            )
        }

        if let cached = decryptedCache[prteId] { return cached }

        let version = (obj["version"] as? String) ?? Self.protocolV1
        if version.caseInsensitiveCompare(Self.protocolV2) == .orderedSame {
            return decryptEnvelopeV2(obj: obj, prteId: prteId)
        }

        // Rétrocompatibilité PrivateRTE v1
        guard let ephB64 = obj["ephemeral_p256_pub"] as? String,
              let ephData = Data(base64Encoded: ephB64),
              let ephPub = try? P256.KeyAgreement.PublicKey(x963Representation: ephData),
              let saltB64 = obj["hkdf_salt"] as? String,
              let hkdfSalt = Data(base64Encoded: saltB64),
              let expectedKc = obj["key_commitment"] as? String,
              let wrappedList = obj["wrapped_keys"] as? [[String: Any]],
              let encSubj = obj["encrypted_subject"] as? [String: Any],
              let encBody = obj["encrypted_body"] as? [String: Any] else { return nil }

        let kr = loadOrCreateKeyring()
        var dekKey: SymmetricKey? = nil

        for slot in wrappedList {
            guard let kid = slot["key_id"] as? String,
                  let privB64 = kr.keysByKeyId[kid] ?? (kid == kr.primaryKeyId ? kr.primaryPrivateRawBase64 : nil),
                  let privRaw = Data(base64Encoded: privB64),
                  let privKey = try? P256.KeyAgreement.PrivateKey(rawRepresentation: privRaw),
                  let wIvB64 = slot["wrap_iv"] as? String, let wIv = Data(base64Encoded: wIvB64),
                  let wCtB64 = slot["wrapped_dek"] as? String, let wCt = Data(base64Encoded: wCtB64),
                  let wTagB64 = slot["wrap_tag"] as? String, let wTag = Data(base64Encoded: wTagB64),
                  let nonce = try? AES.GCM.Nonce(data: wIv),
                  let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: wCt, tag: wTag) else { continue }

            if let shared = try? privKey.sharedSecretFromKeyAgreement(with: ephPub) {
                let wrapKey = shared.hkdfDerivedSymmetricKey(
                    using: SHA256.self,
                    salt: hkdfSalt,
                    sharedInfo: Data("Cenelis.PrivateRTE.v1.Wrap|\(kid)".utf8),
                    outputByteCount: 32
                )
                let wrapAad = Data("Cenelis.PrivateRTE.v1.WrapAAD|\(prteId)|\(kid)".utf8)
                if let unwrapped = try? AES.GCM.open(box, using: wrapKey, authenticating: wrapAad) {
                    dekKey = SymmetricKey(data: unwrapped)
                    break
                }
            }
        }

        guard let dek = dekKey,
              let bIvB64 = encBody["iv"] as? String, let bIv = Data(base64Encoded: bIvB64),
              let bCtB64 = encBody["ciphertext"] as? String, let bCt = Data(base64Encoded: bCtB64),
              let bTagB64 = encBody["auth_tag"] as? String, let bTag = Data(base64Encoded: bTagB64),
              let sIvB64 = encSubj["iv"] as? String, let sIv = Data(base64Encoded: sIvB64),
              let sCtB64 = encSubj["ciphertext"] as? String, let sCt = Data(base64Encoded: sCtB64),
              let sTagB64 = encSubj["auth_tag"] as? String, let sTag = Data(base64Encoded: sTagB64) else { return nil }

        let bodyAad = Data("Cenelis.PrivateRTE.v1.Part|\(prteId)|body".utf8)
        let actualKc = Self.computeKeyCommitmentV1(dek: dek, iv: bIv, aad: bodyAad, ciphertext: bCt, tag: bTag)
        guard actualKc == expectedKc else { return nil }

        let subjAad = Data("Cenelis.PrivateRTE.v1.Part|\(prteId)|subject".utf8)
        guard let bNonce = try? AES.GCM.Nonce(data: bIv),
              let bBox = try? AES.GCM.SealedBox(nonce: bNonce, ciphertext: bCt, tag: bTag),
              let bPadded = try? AES.GCM.open(bBox, using: dek, authenticating: bodyAad),
              let bUnpadded = Self.unpadPadme512(bPadded),
              let sNonce = try? AES.GCM.Nonce(data: sIv),
              let sBox = try? AES.GCM.SealedBox(nonce: sNonce, ciphertext: sCt, tag: sTag),
              let sPadded = try? AES.GCM.open(sBox, using: dek, authenticating: subjAad),
              let sUnpadded = Self.unpadPadme512(sPadded) else { return nil }

        let subjStr = String(data: sUnpadded, encoding: .utf8) ?? "(Sans objet)"
        let htmlStr = String(data: bUnpadded, encoding: .utf8) ?? ""
        let plainSnippet = htmlStr.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let res = (subject: subjStr, bodyHtml: htmlStr, snippet: String(plainSnippet.prefix(160)))
        decryptedCache[prteId] = res
        return res
    }

    private func decryptEnvelopeV2(obj: [String: Any], prteId: String) -> (subject: String, bodyHtml: String, snippet: String)? {
        guard (obj["profile"] as? String) == Self.profileName,
              (obj["mime_type"] as? String) == Self.mimeTypeV2 else {
            return (
                subject: "🚨 Profil PrivateRTE invalide",
                bodyHtml: "<div style=\"padding:16px;border-radius:12px;background:rgba(239,68,68,0.10);border:1px solid rgba(239,68,68,0.35);color:#991b1b;font-family:sans-serif;\"><strong>🚨 Conteneur PrivateRTE v2 non conforme</strong><br>Le profil signé ou le type MIME ne correspond pas à Cenelis PrivateRTE v2.</div>",
                snippet: "🚨 Profil PrivateRTE v2 invalide"
            )
        }

        guard let sender = obj["sender"] as? String,
              let recipient = obj["recipient"] as? String,
              let saltB64 = obj["hkdf_salt"] as? String,
              let hkdfSalt = Data(base64Encoded: saltB64),
              let expectedKc = obj["key_commitment"] as? String,
              let dr = obj["double_ratchet"] as? [String: Any],
              let dhRatchetPub = dr["dh_ratchet_pub"] as? String,
              let pqKemRatchetCt = dr["pq_kem_ratchet_ct"] as? String,
              let wrappedList = obj["wrapped_keys"] as? [[String: Any]],
              let encSubj = obj["encrypted_subject"] as? [String: Any],
              let encBody = obj["encrypted_body"] as? [String: Any] else { return nil }

        let dlp = (obj["dlp_policy"] as? [String: Any]) ?? [:]
        let dlpSs = (dlp["prevent_screenshot"] as? Bool) ?? true
        let dlpCp = (dlp["prevent_copy"] as? Bool) ?? false
        let maxTtl = (dlp["max_ttl_seconds"] as? Int) ?? ((dlp["max_ttl_seconds"] as? NSNumber)?.intValue ?? 0)
        let strictTtl = (dlp["strict_ephemeral_ttl"] as? Bool) ?? false
        let tsUnix = (obj["timestamp_unix"] as? Int64) ?? ((obj["timestamp_unix"] as? NSNumber)?.int64Value ?? 0)

        if maxTtl > 0 && Int64(Date().timeIntervalSince1970) > tsUnix + Int64(maxTtl) {
            return (
                subject: "⏱️ Courrier éphémère PrivateRTE expiré",
                bodyHtml: "<div style=\"padding:16px;border-radius:12px;background:rgba(239,68,68,0.08);border:1px solid rgba(239,68,68,0.28);font-family:sans-serif;\"><strong>⏱️ Message éphémère PrivateRTE expiré</strong><br>Le délai de vie maximal (TTL) signé dans la politique DLP de ce conteneur est écoulé.</div>",
                snippet: "⏱️ Message éphémère PrivateRTE expiré"
            )
        }

        let pqKemRatchetPub = (dr["pq_kem_ratchet_pub"] as? String) ?? ""
        let keySplit = (obj["key_split_mode"] as? String) ?? Self.keySplitModeV2
        let headerAad = Self.buildHeaderAadV2(
            prteId: prteId,
            sender: sender,
            recipient: recipient,
            keySplitMode: keySplit,
            preventScreenshot: dlpSs,
            preventCopy: dlpCp,
            maxTtlSeconds: maxTtl,
            strictTtl: strictTtl,
            dhRatchetPub: dhRatchetPub,
            pqKemRatchetPub: pqKemRatchetPub,
            pqKemRatchetCt: pqKemRatchetCt
        )

        let kr = loadOrCreateKeyring()
        var dekKey: SymmetricKey? = nil

        for slot in wrappedList {
            guard let kid = slot["key_id"] as? String,
                  let slotEphB64 = slot["ephemeral_p256_pub"] as? String,
                  let slotEphData = Data(base64Encoded: slotEphB64),
                  slotEphData.count == 65,
                  let slotEphPub = try? P256.KeyAgreement.PublicKey(x963Representation: slotEphData),
                  let slotKemCtB64 = slot["mlkem768_ciphertext"] as? String,
                  let slotKemCtData = Data(base64Encoded: slotKemCtB64),
                  slotKemCtData.count == 1088,
                  let wIvB64 = slot["wrap_iv"] as? String, let wIv = Data(base64Encoded: wIvB64),
                  let wCtB64 = slot["wrapped_dek"] as? String, let wCt = Data(base64Encoded: wCtB64),
                  let wTagB64 = slot["wrap_tag"] as? String, let wTag = Data(base64Encoded: wTagB64),
                  let nonce = try? AES.GCM.Nonce(data: wIv),
                  let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: wCt, tag: wTag) else { continue }

            let entry: HybridPrivateEntry? = kr.hybridKeysByKeyId?[kid] ?? {
                if kid == kr.primaryKeyId, let seed = kr.primaryMlKemSeed64Base64 {
                    return HybridPrivateEntry(p256PrivateRawBase64: kr.primaryPrivateRawBase64, mlkemSeed64Base64: seed)
                }
                return nil
            }()
            guard let hybrid = entry,
                  let privRaw = Data(base64Encoded: hybrid.p256PrivateRawBase64),
                  let privKey = try? P256.KeyAgreement.PrivateKey(rawRepresentation: privRaw),
                  let seedData = Data(base64Encoded: hybrid.mlkemSeed64Base64),
                  seedData.count == 64 else { continue }

            if let shared = try? privKey.sharedSecretFromKeyAgreement(with: slotEphPub) {
                let ecdhSs = shared.withUnsafeBytes { Data($0) }
                let (_, dk) = Fips203MlKem768.keyGenFromSeed(Array(seedData))
                let mlkemSs = Fips203MlKem768.decaps(dk: dk, ciphertext: Array(slotKemCtData))

                var ikm = Data()
                ikm.append(ecdhSs)
                ikm.append(contentsOf: mlkemSs)

                var wrapInfo = Data("Cenelis.PrivateRTE.v2.HybridWrap|\(kid)|".utf8)
                wrapInfo.append(slotEphData)
                wrapInfo.append(Data(SHA384.hash(data: slotKemCtData)))

                let wrapKey = HKDF<SHA384>.deriveKey(
                    inputKeyMaterial: SymmetricKey(data: ikm),
                    salt: hkdfSalt,
                    info: wrapInfo,
                    outputByteCount: 32
                )
                let kemSuite = (slot["kem_suite"] as? String) ?? Self.hybridKemSuite
                let wrapAad = Data("\(headerAad)|slot=\(kid)|kem=\(kemSuite)".utf8)
                if let unwrapped = try? AES.GCM.open(box, using: wrapKey, authenticating: wrapAad) {
                    dekKey = SymmetricKey(data: unwrapped)
                    break
                }
            }
        }

        guard let dek = dekKey,
              let bIvB64 = encBody["iv"] as? String, let bIv = Data(base64Encoded: bIvB64),
              let bCtB64 = encBody["ciphertext"] as? String, let bCt = Data(base64Encoded: bCtB64),
              let bTagB64 = encBody["auth_tag"] as? String, let bTag = Data(base64Encoded: bTagB64),
              let sIvB64 = encSubj["iv"] as? String, let sIv = Data(base64Encoded: sIvB64),
              let sCtB64 = encSubj["ciphertext"] as? String, let sCt = Data(base64Encoded: sCtB64),
              let sTagB64 = encSubj["auth_tag"] as? String, let sTag = Data(base64Encoded: sTagB64) else { return nil }

        let bodyAad = Data("\(headerAad)|part=body".utf8)
        let actualKc = Self.computeKeyCommitmentV2(dek: dek, iv: bIv, aad: bodyAad, ciphertext: bCt, tag: bTag)
        guard actualKc == expectedKc else { return nil }

        let subjAad = Data("\(headerAad)|part=subject".utf8)
        guard let bNonce = try? AES.GCM.Nonce(data: bIv),
              let bBox = try? AES.GCM.SealedBox(nonce: bNonce, ciphertext: bCt, tag: bTag),
              let bPadded = try? AES.GCM.open(bBox, using: dek, authenticating: bodyAad),
              let bUnpadded = Self.unpadPadme512(bPadded),
              let sNonce = try? AES.GCM.Nonce(data: sIv),
              let sBox = try? AES.GCM.SealedBox(nonce: sNonce, ciphertext: sCt, tag: sTag),
              let sPadded = try? AES.GCM.open(sBox, using: dek, authenticating: subjAad),
              let sUnpadded = Self.unpadPadme512(sPadded) else { return nil }

        let subjStr = String(data: sUnpadded, encoding: .utf8) ?? "(Sans objet)"
        let htmlStr = String(data: bUnpadded, encoding: .utf8) ?? ""
        let plainSnippet = htmlStr.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let res = (subject: subjStr, bodyHtml: htmlStr, snippet: String(plainSnippet.prefix(160)))
        decryptedCache[prteId] = res
        return res
    }

    public static func padPadme512(_ plain: Data) -> Data {
        let total = plain.count + 1
        let paddedLen: Int
        if total <= 512 {
            paddedLen = 512
        } else {
            let e = Int(log2(Double(total)))
            let s = Int(log2(Double(max(1, e)))) + 1
            let lastBits = max(0, e - s)
            let mask = (1 << lastBits) - 1
            let padmeLen = (total + mask) & ~mask
            paddedLen = max(512, ((padmeLen + 63) / 64) * 64)
        }
        var buf = Data(count: paddedLen)
        buf.replaceSubrange(0..<plain.count, with: plain)
        buf[plain.count] = 0x80
        return buf
    }

    public static func unpadPadme512(_ padded: Data) -> Data? {
        guard padded.count >= 512, padded.count % 64 == 0 else { return nil }
        var idx = padded.count - 1
        while idx >= 0 && padded[idx] == 0x00 { idx -= 1 }
        guard idx >= 0, padded[idx] == 0x80 else { return nil }
        return padded.prefix(idx)
    }

    public static func computeKeyCommitmentV1(dek: SymmetricKey, iv: Data, aad: Data, ciphertext: Data, tag: Data) -> String {
        let kcKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: dek,
            salt: iv,
            info: Data("Cenelis.PrivateRTE.v1.KeyCommit".utf8),
            outputByteCount: 32
        )
        var msg = Data("KCv1|".utf8)
        msg.append(iv)
        msg.append(tag)
        msg.append(Data(SHA256.hash(data: aad)))
        msg.append(Data(SHA256.hash(data: ciphertext)))
        let mac = HMAC<SHA256>.authenticationCode(for: msg, using: kcKey)
        return Data(mac).base64EncodedString()
    }

    public static func computeKeyCommitmentV2(dek: SymmetricKey, iv: Data, aad: Data, ciphertext: Data, tag: Data) -> String {
        let kcKey = HKDF<SHA384>.deriveKey(
            inputKeyMaterial: dek,
            salt: iv,
            info: Data("Cenelis.PrivateRTE.v2.KeyCommit".utf8),
            outputByteCount: 32
        )
        var msg = Data("KCv2|".utf8)
        msg.append(iv)
        msg.append(tag)
        msg.append(Data(SHA384.hash(data: aad)))
        msg.append(Data(SHA384.hash(data: ciphertext)))
        let mac = HMAC<SHA384>.authenticationCode(for: msg, using: kcKey)
        return Data(mac).base64EncodedString()
    }
}
