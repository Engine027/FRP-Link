import Foundation
import Security

struct LibraryFile {
    let url: URL
    static let standard = LibraryFile(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("FRPLink/servers.json"))

    func load() throws -> Library {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { return Library() }
        var library = try JSONDecoder().decode(Library.self, from: data)
        try library.normalize()
        return library
    }

    func save(_ library: Library) throws {
        let data = try JSONEncoder().encode(library)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

enum TokenStore {
    private static func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.frplink.server-token",
         kSecAttrAccount as String: id.uuidString]
    }

    static func add(_ value: String, id: UUID) throws {
        guard !value.isEmpty, value == value.trimmed, value.utf8.count <= 2048,
              value.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw ClientError("Token 不能有首尾空格、换行或控制字符，最多 2048 字节。")
        }
        var request = query(id)
        request[kSecAttrLabel as String] = "FRP Link · 服务器 Token"
        request[kSecValueData as String] = Data(value.utf8)
        request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        try check(SecItemAdd(request as CFDictionary, nil))
    }

    static func read(_ id: UUID) throws -> String {
        var request = query(id)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        if status == errSecItemNotFound { throw ClientError("未找到已保存的 Token，请编辑服务器并重新填写。") }
        try check(status)
        guard let data = value as? Data, let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            throw ClientError("无法读取 Token，请编辑服务器并重新填写。")
        }
        return token
    }

    static func remove(_ id: UUID) throws {
        let status = SecItemDelete(query(id) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "错误码 \(status)"
            throw ClientError("钥匙串操作失败。\(detail)")
        }
    }
}
