import Foundation
import CryptoKit
import Network
import Security

// 同期の設定と、いつ同期するかの制御。ノートの状態は NoteStore だけが持つ。

@MainActor final class SyncManager: ObservableObject {
    enum Status: Equatable { case off, busy, ok(String), offline, error(String) }
    @Published private(set) var status: Status = .off
    @Published private(set) var repo: String?
    @Published private(set) var lastOK: Date?

    private let store: NoteStore
    private let state: SyncState
    private var secrets: (token: String, key: SymmetricKey)?
    private var running = false, again = false
    private var pending: Task<Void, Never>?
    private var poll: Task<Void, Never>?
    private let monitor = NWPathMonitor()
    private static let repoKey = "sync.repo"
    private static let idle: UInt64 = 15_000_000_000 // 入力が止まってから送るまで（GitHub の書き込み回数制限のため）
    private static let interval: UInt64 = 60_000_000_000

    init(store: NoteStore) {
        self.store = store
        let url = store.rootURL.appendingPathComponent("sync-state.json")
        state = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) } ?? SyncState()
        repo = UserDefaults.standard.string(forKey: Self.repoKey)
        store.onUserChange = { [weak self] in Task { @MainActor in self?.schedule() } }
        store.onPurge = { [weak self] id in MainActor.assumeIsolated { self?.recordPurge(id) } }
        if repo != nil { status = .ok("") }
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                guard let self = self, self.repo != nil else { return }
                if online { self.run() } else { self.status = .offline }
            }
        }
        monitor.start(queue: .global(qos: .utility))
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.interval)
                guard let self = self else { return }
                if self.pending == nil { self.run() }
            }
        }
    }

    var statusText: String {
        switch status {
        case .off: return "オフ"
        case .busy: return "同期しています…"
        case .offline: return "オフラインです。つながったら同期します"
        case .error(let m): return m
        case .ok(let extra):
            guard let d = lastOK else { return "オン" }
            return "同期済み（\(d.formatted(date: .omitted, time: .shortened))）\(extra)"
        }
    }

    private func saveState() {
        let url = store.rootURL.appendingPathComponent("sync-state.json")
        try? JSONEncoder().encode(state).write(to: url, options: .atomic)
    }

    private func recordPurge(_ id: UUID) {
        // 一度も送っていないノートは、伝える相手がいない
        guard repo != nil, state.notes[id.uuidString] != nil else { return }
        state.purges.append(id.uuidString)
        saveState(); schedule()
    }

    func connect(repo: String, token: String, passphrase: String) async throws {
        let r = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let opened = try await SyncCrypto.openVault(try GitHubRemote(repo: r, token: t), passphrase: passphrase)
        if state.vault != opened.vault || state.repo != r { // 違う保存先なら最初から
            state.notes = [:]; state.purges = []
            state.vault = opened.vault; state.repo = r
            saveState()
        }
        try Keychain.set("token", Data(t.utf8))
        try Keychain.set("key", opened.key.withUnsafeBytes { Data($0) })
        secrets = (t, opened.key)
        UserDefaults.standard.set(r, forKey: Self.repoKey)
        self.repo = r
        run()
    }

    func disconnect() {
        Keychain.remove("token"); Keychain.remove("key")
        UserDefaults.standard.removeObject(forKey: Self.repoKey)
        secrets = nil; repo = nil; status = .off
        pending?.cancel(); pending = nil
    }

    func schedule() {
        guard repo != nil else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.idle)
            if Task.isCancelled { return }
            self?.run()
        }
    }

    func run() {
        guard let repo = repo else { return }
        if running { again = true; return }
        pending?.cancel(); pending = nil
        running = true; status = .busy
        Task {
            let next: Status
            do {
                let s = try loadSecrets()
                let r = try await SyncEngine.syncOnce(local: store, remote: try GitHubRemote(repo: repo, token: s.token),
                                                      key: s.key, state: state, save: { self.saveState() })
                store.saveNow()
                lastOK = Date()
                var extra = ""
                if r.conflicts > 0 { extra += " 同時に編集されたノートを競合コピーとして \(r.conflicts) 件残しました" }
                if r.skipped > 0 { extra += " 未処理 \(r.skipped) 件は次回に再試行します" }
                next = .ok(extra)
            } catch let e as SyncError {
                next = e.code == .offline ? .offline : .error(e.message)
            } catch { next = .error("同期に失敗しました") }
            running = false
            if self.repo != nil { status = next }
            if again { again = false; schedule() }
        }
    }

    private func loadSecrets() throws -> (token: String, key: SymmetricKey) {
        if let s = secrets { return s }
        guard let t = Keychain.get("token").flatMap({ String(data: $0, encoding: .utf8) }), let k = Keychain.get("key") else {
            throw SyncError(code: .keychain, message: "キーチェーンから鍵を読めません。同期をオフにして設定し直してください")
        }
        let s = (t, SymmetricKey(data: k))
        secrets = s
        return s
    }
}

enum Keychain {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "koikoi-sync", kSecAttrAccount as String: account]
    }
    static func set(_ account: String, _ data: Data) throws {
        SecItemDelete(query(account) as CFDictionary)
        var q = query(account)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
            throw SyncError(code: .keychain, message: "キーチェーンに保存できません")
        }
    }
    static func get(_ account: String) -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }
    static func remove(_ account: String) { SecItemDelete(query(account) as CFDictionary) }
}

// MARK: - NoteStore とのつなぎ

extension NoteStore: SyncLocal {
    func syncIDs() -> [UUID] { notes.map(\.id) }
    func syncNote(_ id: UUID) -> Note? { notes.first { $0.id == id } }

    func syncReplace(_ n: Note, expected: String) -> Bool {
        guard let i = notes.firstIndex(where: { $0.id == n.id }), SyncText.canonical(notes[i]) == expected else { return false }
        // 入力の直後は、カーソルや日本語変換を壊さないよう次回に回す
        if n.id == selectedID, abs(notes[i].updated.timeIntervalSinceNow) < 5 { return false }
        applySync { notes[i] = n }
        return true
    }
    func syncAdd(_ n: Note) { applySync { notes.append(n) } }
    func syncRemove(_ id: UUID, expected: String) -> Bool {
        guard let i = notes.firstIndex(where: { $0.id == id }), SyncText.canonical(notes[i]) == expected else { return false }
        applySync { _ = notes.remove(at: i) }
        removeFile(id)
        return true
    }
    func syncHasImage(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: imagesURL.appendingPathComponent(name).path)
    }
    func syncReadImage(_ name: String) -> Data? { try? Data(contentsOf: imagesURL.appendingPathComponent(name)) }
    func syncWriteImage(_ name: String, _ data: Data) throws {
        try data.write(to: imagesURL.appendingPathComponent(name), options: .atomic)
        objectWillChange.send()
    }
}
