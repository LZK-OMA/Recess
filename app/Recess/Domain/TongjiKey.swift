import Foundation
#if os(iOS) && canImport(Security)
import Security
#endif

/// Simulator development uses exactly one file, never a cached key. A device
/// has no access to the Mac checkout and uses its own Keychain instead.
enum TongjiKey {
    enum Failure: Error, Equatable {
        case missing, empty, invalidFormat, oversized, unreadable, keychain

        var message: String {
            switch self {
            case .missing: "找不到 api.md。请把文件放在 Mac 的 Recess 项目根目录，与 README.md 同级。"
            case .empty: "api.md 是空的。请填写一行同济 API Key 并保存。"
            case .invalidFormat: "请用 UTF-8 保存 api.md，文件里只写一行同济 API Key。"
            case .oversized: "api.md 超过 4 KB，请只保留一行同济 API Key。"
            case .unreadable: "无法读取 api.md，请检查文件位置和访问权限。"
            case .keychain: "暂时无法访问钥匙串，请解锁设备后重试。"
            }
        }
    }

    private static let maxBytes = 4096

    static var usesProjectFile: Bool {
        #if DEBUG && targetEnvironment(simulator) && !RECESS_FIXTURE
        return true
        #else
        return false
        #endif
    }

    // No Copy Bundle Resources phase and no token in the scheme or build
    // settings. simctl launches outside Xcode can still locate this checkout.
    static func projectDocument(source: String, schemePath: String?) throws -> URL {
        if let schemePath, schemePath.hasPrefix("/") {
            return URL(fileURLWithPath: schemePath).standardizedFileURL
        }
        let suffix = "/app/Recess/Domain/TongjiKey.swift"
        guard source.hasPrefix("/"), source.hasSuffix(suffix) else { throw Failure.unreadable }
        return URL(fileURLWithPath: String(source.dropLast(suffix.count)), isDirectory: true)
            .appendingPathComponent("api.md")
    }

    static var isolated: Bool {
        #if os(iOS) && canImport(Security) && !RECESS_FIXTURE
        let process = ProcessInfo.processInfo
        return process.arguments.contains("-recess-ui-testing")
            || process.environment["XCTestConfigurationFilePath"] != nil
            || process.environment["XCTestBundlePath"] != nil
        #else
        return true
        #endif
    }

    static func validate(_ text: String) throws -> String {
        guard text.utf8.count <= maxBytes else { throw Failure.oversized }
        let content = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let key = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw Failure.empty }
        // One opaque token. Reject headers, assignments, Markdown and multiple keys.
        guard (16...512).contains(key.utf8.count),
              key.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._~+/-]*={0,2}\z"#,
                        options: .regularExpression) != nil else { throw Failure.invalidFormat }
        return key
    }

    static func readDocument(_ url: URL) throws -> String {
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else { throw Failure.invalidFormat }
        do {
            let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Failure.unreadable }
            guard (info.fileSize ?? 0) <= maxBytes else { throw Failure.oversized }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var bytes = Data()
            while let block = try handle.read(upToCount: maxBytes + 1 - bytes.count), !block.isEmpty {
                bytes.append(block)
                guard bytes.count <= maxBytes else { throw Failure.oversized }
            }
            guard let text = String(data: bytes, encoding: .utf8) else { throw Failure.invalidFormat }
            return try validate(text)
        } catch let error as Failure {
            throw error
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            throw Failure.missing
        } catch {
            throw Failure.unreadable
        }
    }

    #if os(iOS) && canImport(Security)
    static func importDocument(_ url: URL) throws {
        guard !isolated, !usesProjectFile else { throw Failure.keychain }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        // File providers can download the document or hand us a coordinated URL.
        var coordinationError: NSError?
        var read: Result<String, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
            read = Result { try readDocument(file) }
        }
        guard coordinationError == nil, let read else { throw Failure.unreadable }
        try save(read.get())
    }

    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "com.lzkoma.Recess.tongji",
         kSecAttrAccount: "agi.tongji.edu.cn",
         kSecAttrSynchronizable: false]
    }
    #endif

    /// Checking status does not fetch the credential into the UI.
    static func hasKey() throws -> Bool {
        guard !isolated else { return false }
        if usesProjectFile { return try load() != nil }
        #if os(iOS) && canImport(Security)
        switch SecItemCopyMatching(item as CFDictionary, nil) {
        case errSecSuccess: return true
        case errSecItemNotFound: return false
        default: throw Failure.keychain
        }
        #else
        return false
        #endif
    }

    static func load() throws -> String? {
        guard !isolated else { return nil }
        #if DEBUG && targetEnvironment(simulator) && !RECESS_FIXTURE
        let url = try projectDocument(source: #filePath, schemePath: ProcessInfo.processInfo.environment["RECESS_API_FILE"])
        return try readDocument(url)
        #else
        #if os(iOS) && canImport(Security)
        var query = item
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let text = String(data: data, encoding: .utf8) else { throw Failure.keychain }
        return try validate(text)
        #else
        return nil
        #endif
        #endif
    }

    static func save(_ key: String) throws {
        guard !isolated, !usesProjectFile else { throw Failure.keychain }
        #if os(iOS) && canImport(Security)
        let data = Data(try validate(key).utf8)
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        // Failed replacements must leave the existing item intact.
        var status = SecItemUpdate(item as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let newItem = item.merging(attributes) { _, value in value }
            status = SecItemAdd(newItem as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.keychain }
        #else
        throw Failure.keychain
        #endif
    }

    static func remove() throws {
        guard !isolated, !usesProjectFile else { throw Failure.keychain }
        #if os(iOS) && canImport(Security)
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain }
        #else
        throw Failure.keychain
        #endif
    }
}
