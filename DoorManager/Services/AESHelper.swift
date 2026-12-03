import Foundation
import CommonCrypto

/// Matches the Arduino sketch: AES-256 ECB, key = challenge token zero-padded to 32 bytes,
/// plaintext = password zero-padded to 16 bytes, result sent as hex.
enum AESHelper {
    static func encryptPassword(_ password: String, token: String) -> String? {
        var key = [UInt8](repeating: 0, count: 32)
        for (i, b) in Array(token.utf8).prefix(32).enumerated() { key[i] = b }

        var block = [UInt8](repeating: 0, count: 16)
        for (i, b) in Array(password.utf8).prefix(16).enumerated() { block[i] = b }

        var output = [UInt8](repeating: 0, count: 32)
        let outputCapacity = output.count
        var moved = 0

        let status = CCCrypt(
            CCOperation(kCCEncrypt),
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(kCCOptionECBMode),
            key, key.count,
            nil,
            block, block.count,
            &output, outputCapacity,
            &moved)

        guard status == kCCSuccess, moved >= 16 else { return nil }
        return output.prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}
