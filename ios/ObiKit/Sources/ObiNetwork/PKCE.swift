// 使用系统随机数和 SHA-256 生成 OAuth PKCE 参数。
import CryptoKit
import Foundation
import Security

/// RFC 7636 S256 的 verifier 与 challenge。
public enum PKCE {
    /// 用 32 字节的系统随机数生成 43 字符的 verifier。
    public static func generateVerifier() throws -> String {
        var bytes = Data(count: 32)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw OAuthError.randomnessUnavailable(status) }
        return base64URL(bytes)
    }

    /// 对 verifier 做 SHA-256，再编码为无填充的 base64url。
    public static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ bytes: Data) -> String {
        bytes.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
