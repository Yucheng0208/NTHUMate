import Foundation

/// Key-value storage shared by the app and the widget extension.
///
/// 1. App Group `UserDefaults` when the build is signed with a development team.
/// 2. Otherwise a plist in `~/Library/Application Support/NTHU Mate Shared/`, which both sandboxed
///    targets may read and write through the `temporary-exception.files.home-relative-path`
///    entitlement. This keeps widgets working with ad-hoc signing (no Apple ID).
/// 3. Otherwise the process's own `UserDefaults` (widgets then show a notice).
final class SharedDefaults: @unchecked Sendable {
    enum Backend { case appGroup(UserDefaults), file(URL), local(UserDefaults) }

    let backend: Backend
    private let lock = NSLock()
    private var cache: [String: Any] = [:]
    private var cacheDate: Date?

    init(backend: Backend) { self.backend = backend }

    var isShared: Bool {
        switch backend {
        case .appGroup, .file: return true
        case .local: return false
        }
    }

    // MARK: UserDefaults-like API

    func object(forKey key: String) -> Any? {
        switch backend {
        case .appGroup(let d), .local(let d): return d.object(forKey: key)
        case .file(let url):
            lock.lock(); defer { lock.unlock() }
            reloadIfNeeded(url)
            return cache[key]
        }
    }

    func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
    func string(forKey key: String) -> String? { object(forKey: key) as? String }
    func stringArray(forKey key: String) -> [String]? { object(forKey: key) as? [String] }

    func set(_ value: Any?, forKey key: String) {
        switch backend {
        case .appGroup(let d), .local(let d): d.set(value, forKey: key)
        case .file(let url):
            lock.lock(); defer { lock.unlock() }
            reloadIfNeeded(url)
            cache[key] = value
            write(url)
        }
    }

    func removeObject(forKey key: String) { set(nil, forKey: key) }

    // MARK: File backend

    private func modificationDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Picks up writes made by the other process (app ↔ widget).
    private func reloadIfNeeded(_ url: URL) {
        let modified = modificationDate(url)
        guard modified != cacheDate else { return }
        if let data = try? Data(contentsOf: url),
           let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            cache = dict
        } else if modified == nil {
            cache = [:]
        }
        cacheDate = modified
    }

    private func write(_ url: URL) {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: cache, format: .binary, options: 0) else { return }
        try? data.write(to: url, options: .atomic)
        cacheDate = modificationDate(url)
    }

    // MARK: Setup

    /// The real home folder (inside the sandbox `NSHomeDirectory()` points at the container).
    static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var sharedFolder: URL {
        realHome.appendingPathComponent("Library/Application Support/NTHU Mate Shared", isDirectory: true)
    }

    /// Folder used before the app was renamed to NTHU Mate.
    static var legacyFolder: URL {
        realHome.appendingPathComponent("Library/Application Support/NTHUMods Shared", isDirectory: true)
    }

    static func make(appGroupID: String, appGroupUsable: Bool) -> SharedDefaults {
        if appGroupUsable, let suite = UserDefaults(suiteName: appGroupID) {
            return SharedDefaults(backend: .appGroup(suite))
        }
        let folder = sharedFolder
        let file = folder.appendingPathComponent("shared.plist")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // One-time copy of data saved by the earlier (NTHUMods-named) build.
            let legacy = legacyFolder.appendingPathComponent("shared.plist")
            if !FileManager.default.fileExists(atPath: file.path), FileManager.default.fileExists(atPath: legacy.path) {
                try? FileManager.default.copyItem(at: legacy, to: file)
            }
            if !FileManager.default.fileExists(atPath: file.path) {
                let empty = try PropertyListSerialization.data(fromPropertyList: [String: Any](), format: .binary, options: 0)
                try empty.write(to: file, options: .atomic)
            }
            guard FileManager.default.isWritableFile(atPath: file.path) else { throw CocoaError(.fileWriteNoPermission) }
            let store = SharedDefaults(backend: .file(file))
            store.migrateFromStandardIfNeeded()
            return store
        } catch {
            return SharedDefaults(backend: .local(.standard))
        }
    }

    /// Earlier builds saved into the app's own UserDefaults; copy that data over once.
    private func migrateFromStandardIfNeeded() {
        guard case .file = backend, object(forKey: "storage.migrated.v1") == nil else { return }
        let prefixes = ["settings.", "timetable.", "semesters.", "bus.", "schedule.", "citybus.", "bike.", "app."]
        let old = UserDefaults.standard.dictionaryRepresentation()
        for (key, value) in old where prefixes.contains(where: key.hasPrefix) && object(forKey: key) == nil {
            set(value, forKey: key)
        }
        set(true, forKey: "storage.migrated.v1")
    }
}
