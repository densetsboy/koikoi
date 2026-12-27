import Foundation
import CryptoKit
import CommonCrypto

// 同期エンジン（画面に触らない）。PWA/sync.js と同じ規則・同じファイル形式で動く。
// 片方を変えたら、もう片方と SYNC.md も直すこと。

struct SyncError: Error, Equatable {
    enum Code { case conflict, decrypt, passphrase, vault, config, offline, limit, auth, notfound, isPublic, server, keychain }
    let code: Code
    let message: String
    static let conflict = SyncError(code: .conflict, message: "他の端末と同時に更新されました")
}

// MARK: - ノートの正規形

enum SyncText {
    static func canonical(_ n: Note) -> String {
        var c = n
        c.title = n.title.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        c.body = n.body.replacingOccurrences(of: "\r\n", with: "\n")
        return NoteStore.encode(c)
    }
    static func hash(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
    static func isBlank(_ n: Note) -> Bool {
        n.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && n.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && n.tags.isEmpty
    }
    static func seconds(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }

    /// 本文中の ![..](images/xxx.png) と ![..](img_xxx) から、画像のファイル名を取り出す
    static func imageNames(_ body: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"!\[[^\]\n]*\]\(([^)\n]+)\)"#) else { return [] }
        var out: [String] = []
        for m in re.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
            guard let r = Range(m.range(at: 1), in: body) else { continue }
            var p = String(body[r])
            if p.hasPrefix("images/") { p = String(p.dropFirst(7)) } else if !p.hasPrefix("img_") { continue }
            if p.range(of: #"\A[A-Za-z0-9_-][A-Za-z0-9_.-]{0,120}\z"#, options: .regularExpression) != nil,
               !out.contains(p) { out.append(p) }
        }
        return out
    }
}

// MARK: - 保存先と端末側の約束

/// 版（version）が合わない書き込みは SyncError.conflict で拒否する
protocol SyncRemote {
    func list() async throws -> [String: String]
    func get(_ path: String, version: String) async throws -> Data
    func put(_ path: String, _ data: Data, version: String?) async throws -> String
    func remove(_ path: String, version: String) async throws
}

@MainActor protocol SyncLocal: AnyObject {
    func syncIDs() -> [UUID]
    func syncNote(_ id: UUID) -> Note?
    /// 中身が expected のままなら置き換える。編集されていたら false
    func syncReplace(_ n: Note, expected: String) -> Bool
    func syncAdd(_ n: Note)
    func syncRemove(_ id: UUID, expected: String) -> Bool
    func syncHasImage(_ name: String) -> Bool
    func syncReadImage(_ name: String) -> Data?
    func syncWriteImage(_ name: String, _ data: Data) throws
}

final class SyncState: Codable {
    struct Base: Codable { var v: String; var h: String; var old: [String] }
    var vault = ""
    var repo = ""
    var notes: [String: Base] = [:]
    var purges: [String] = []
}

struct SyncResult { var up = 0, down = 0, conflicts = 0, skipped = 0 }

// MARK: - 暗号化（PBKDF2-SHA256 + AES-256-GCM）

enum SyncCrypto {
    static let vaultPath = "koikoi.json"
    static let iterations = 600_000
    static let minPassphrase = 10

    struct Vault: Codable {
        var app: String, format: Int, kdf: String, iterations: Int, salt: String, check: String
    }

    /// NFKC。Apple の互換正規化は半角カナの濁点（ｶﾞ）を合成しないまま返すので、もう一度合成する
    static func normalized(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping.precomposedStringWithCanonicalMapping
    }

    static func deriveKey(_ passphrase: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        let pw = Array(normalized(passphrase).utf8)
        let saltBytes = [UInt8](salt)
        var out = [UInt8](repeating: 0, count: 32)
        let status = pw.withUnsafeBytes { p in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                 p.bindMemory(to: CChar.self).baseAddress, pw.count,
                                 saltBytes, saltBytes.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &out, out.count)
        }
        guard status == kCCSuccess else { throw SyncError(code: .passphrase, message: "合言葉から鍵を作れません") }
        return SymmetricKey(data: out)
    }

    /// 形式: iv(12) + 暗号文 + tag(16)。path を認証に含め、ファイルの入れ替えを検出する
    static func seal(_ key: SymmetricKey, _ path: String, _ data: Data, nonce: AES.GCM.Nonce = .init()) throws -> Data {
        guard let d = try AES.GCM.seal(data, using: key, nonce: nonce, authenticating: Data(path.utf8)).combined
        else { throw SyncError(code: .decrypt, message: "暗号化に失敗しました") }
        return d
    }

    static func open(_ key: SymmetricKey, _ path: String, _ data: Data) throws -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key, authenticating: Data(path.utf8))
        } catch { throw SyncError(code: .decrypt, message: "暗号を解けないファイルがあります") }
    }

    /// 保存先を開く。初回は塩と確認用データを作る
    static func openVault(_ remote: SyncRemote, passphrase: String) async throws -> (key: SymmetricKey, vault: String) {
        guard normalized(passphrase).utf16.count >= minPassphrase else {
            throw SyncError(code: .passphrase, message: "合言葉は\(minPassphrase)文字以上にしてください")
        }
        for _ in 0..<2 {
            let files = try await remote.list()
            if let version = files[vaultPath] {
                let data = try await remote.get(vaultPath, version: version)
                guard let v = try? JSONDecoder().decode(Vault.self, from: data), v.app == "koikoi", v.format == 1,
                      (100_000...5_000_000).contains(v.iterations),
                      let salt = Data(base64Encoded: v.salt), let check = Data(base64Encoded: v.check) else {
                    throw SyncError(code: .vault, message: "保存先の形式が読めません")
                }
                let key = try await derive(passphrase, salt, v.iterations)
                guard (try? open(key, vaultPath, check)) != nil else {
                    throw SyncError(code: .passphrase, message: "合言葉が違います")
                }
                return (key, v.salt)
            }
            if files.keys.contains(where: { $0.hasPrefix("posts/") || $0.hasPrefix("images/") || $0.hasPrefix("purged/") }) {
                throw SyncError(code: .vault, message: "保存先の koikoi.json がありません")
            }
            let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
            let key = try await derive(passphrase, salt, iterations)
            let v = Vault(app: "koikoi", format: 1, kdf: "PBKDF2-SHA256", iterations: iterations,
                          salt: salt.base64EncodedString(),
                          check: try seal(key, vaultPath, Data("koikoi".utf8)).base64EncodedString())
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            do { _ = try await remote.put(vaultPath, try enc.encode(v), version: nil) }
            catch let e as SyncError where e.code == .conflict { continue }
            return (key, v.salt)
        }
        throw SyncError.conflict
    }

    private static func derive(_ p: String, _ salt: Data, _ n: Int) async throws -> SymmetricKey {
        try await Task.detached { try deriveKey(p, salt: salt, iterations: n) }.value
    }
}

// MARK: - GitHub の非公開リポジトリ

struct GitHubRemote: SyncRemote {
    let repo: String
    let token: String
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 60
        return URLSession(configuration: c)
    }()

    init(repo: String, token: String) throws {
        guard repo.range(of: #"\A[A-Za-z0-9-]+/[A-Za-z0-9._-]+\z"#, options: .regularExpression) != nil else {
            throw SyncError(code: .config, message: "リポジトリは「名前/リポジトリ名」の形で入力してください")
        }
        self.repo = repo; self.token = token
    }

    private func call(_ method: String, _ path: String, body: [String: String]? = nil, raw: Bool = false) async throws -> Data {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)\(path)") else {
            throw SyncError(code: .config, message: "リポジトリ名が正しくありません")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(raw ? "application/vnd.github.raw+json" : "application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let b = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(b)
        }
        let data: Data, res: URLResponse
        do { (data, res) = try await Self.session.data(for: req) }
        catch { throw SyncError(code: .offline, message: "インターネットにつながっていません") }
        guard let http = res as? HTTPURLResponse else { throw SyncError(code: .server, message: "GitHub のエラー") }
        switch http.statusCode {
        case 200..<300: return data
        case 429: throw SyncError(code: .limit, message: "GitHub の回数制限中です。しばらくして再開します")
        case 403:
            if http.value(forHTTPHeaderField: "retry-after") != nil
                || http.value(forHTTPHeaderField: "x-ratelimit-remaining") == "0" {
                throw SyncError(code: .limit, message: "GitHub の回数制限中です。しばらくして再開します")
            }
            throw SyncError(code: .auth, message: "アクセスキーに書き込みの権限がありません")
        case 401: throw SyncError(code: .auth, message: "アクセスキーが無効か、期限切れです")
        case 409, 422: throw SyncError.conflict
        case 404: throw SyncError(code: .notfound, message: "リポジトリが見つかりません。名前とアクセスキーの対象を確認してください")
        default: throw SyncError(code: .server, message: "GitHub のエラー (\(http.statusCode))")
        }
    }

    private struct Info: Decodable { var `private`: Bool; var size: Int; var default_branch: String }
    private struct Tree: Decodable {
        struct Item: Decodable { var path: String; var type: String; var sha: String }
        var tree: [Item]; var truncated: Bool
    }
    private struct Saved: Decodable { struct Content: Decodable { var sha: String }; var content: Content }

    private func decode<T: Decodable>(_ t: T.Type, _ d: Data) throws -> T {
        do { return try JSONDecoder().decode(t, from: d) }
        catch { throw SyncError(code: .server, message: "GitHub の応答を読めません") }
    }

    func list() async throws -> [String: String] {
        let info = try decode(Info.self, try await call("GET", ""))
        guard info.private else {
            throw SyncError(code: .isPublic, message: "このリポジトリは公開されています。非公開にするまで同期しません")
        }
        let branch = info.default_branch.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "main"
        let data: Data
        do { data = try await call("GET", "/git/trees/\(branch)?recursive=1") }
        catch let e as SyncError where e.code == .conflict && info.size == 0 { return [:] } // 空のリポジトリは 409
        let tree = try decode(Tree.self, data)
        guard !tree.truncated else { throw SyncError(code: .server, message: "ファイルが多すぎて一覧を取得できません") }
        return Dictionary(tree.tree.filter { $0.type == "blob" }.map { ($0.path, $0.sha) }, uniquingKeysWith: { a, _ in a })
    }
    func get(_ path: String, version: String) async throws -> Data {
        try await call("GET", "/git/blobs/\(version)", raw: true)
    }
    func put(_ path: String, _ data: Data, version: String?) async throws -> String {
        var body = ["message": "koikoi sync", "content": data.base64EncodedString()]
        if let v = version { body["sha"] = v }
        return try decode(Saved.self, try await call("PUT", "/contents/\(path)", body: body)).content.sha
    }
    func remove(_ path: String, version: String) async throws {
        _ = try await call("DELETE", "/contents/\(path)", body: ["message": "koikoi sync", "sha": version])
    }
}

// MARK: - 同期
// 規則: 片方だけ変わった → 変わった側を採用。両方変わった → updated が新しい側を採用し、
// 負けた側は「競合コピー」として残す。印（purged/）が無い限り、どちらの側の欠落も削除とは見なさない。

@MainActor enum SyncEngine {
    static func notePath(_ id: UUID) -> String { "posts/\(id.uuidString).md.enc" }
    static func purgePath(_ id: UUID) -> String { "purged/\(id.uuidString).enc" }
    static func imagePath(_ name: String) -> String { "images/\(name).enc" }

    private static func id(_ path: String, prefix: String, suffix: String) -> UUID? {
        guard path.hasPrefix(prefix), path.hasSuffix(suffix),
              path.count == prefix.count + 36 + suffix.count else { return nil }
        let s = String(path.dropFirst(prefix.count).dropLast(suffix.count))
        guard let u = UUID(uuidString: s), u.uuidString == s else { return nil }
        return u
    }

    static func syncOnce(local: SyncLocal, remote: SyncRemote, key: SymmetricKey, state: SyncState,
                         save: () -> Void = {}) async throws -> SyncResult {
        var files = try await remote.list()
        guard files[SyncCrypto.vaultPath] != nil else {
            throw SyncError(code: .vault, message: "保存先の koikoi.json がありません")
        }
        var result = SyncResult()

        func remember(_ id: UUID, _ v: String, _ text: String) {
            let b = state.notes[id.uuidString]
            var old = b?.old ?? []
            if let b = b, b.v != v { old = Array(([b.v] + old).prefix(10)) }
            state.notes[id.uuidString] = .init(v: v, h: SyncText.hash(text), old: old)
            save()
        }
        func forget(_ id: UUID) { state.notes[id.uuidString] = nil; save() }
        func readNote(_ id: UUID, _ v: String) async throws -> Note {
            let data = try SyncCrypto.open(key, notePath(id), try await remote.get(notePath(id), version: v))
            guard let s = String(data: data, encoding: .utf8), let n = NoteStore.decode(s), n.id == id else {
                throw SyncError(code: .decrypt, message: "読めないノートがあります")
            }
            return n
        }
        func upload(_ id: UUID, _ text: String, _ version: String?) async throws {
            let sealed = try SyncCrypto.seal(key, notePath(id), Data(text.utf8))
            remember(id, try await remote.put(notePath(id), sealed, version: version), text)
        }
        // 1件の失敗で全体を止めない。通信・認証の失敗は止める
        func guarded(_ f: () async throws -> Void) async throws {
            do { try await f() }
            catch let e as SyncError where e.code == .conflict || e.code == .decrypt { result.skipped += 1 }
        }

        var purged = Set(files.keys.compactMap { id($0, prefix: "purged/", suffix: ".enc") })

        // 1. この端末で完全に削除したものを伝える
        for s in state.purges {
            guard let id = UUID(uuidString: s) else { state.purges.removeAll { $0 == s }; continue }
            try await guarded {
                func drop() { state.purges.removeAll { $0 == s }; save() }
                let v = files[notePath(id)], b = state.notes[s]
                if local.syncNote(id) != nil { drop(); return }
                if let v = v, let b = b, v != b.v, !b.old.contains(v) { forget(id); drop(); return } // 他の端末が編集済み → 残す
                if !purged.contains(id) {
                    _ = try await remote.put(purgePath(id), try SyncCrypto.seal(key, purgePath(id), Data(s.utf8)), version: nil)
                    purged.insert(id)
                }
                if let v = v { try await remote.remove(notePath(id), version: v); files[notePath(id)] = nil }
                forget(id); drop()
            }
        }

        // 2. 他の端末で完全に削除されたもの
        for id in purged {
            try await guarded {
                if let v = files[notePath(id)] { try await remote.remove(notePath(id), version: v); files[notePath(id)] = nil }
                let b = state.notes[id.uuidString]
                guard let n = local.syncNote(id) else { if b != nil { forget(id) }; return }
                let text = SyncText.canonical(n)
                if let b = b, SyncText.hash(text) == b.h {
                    if local.syncRemove(id, expected: text) { forget(id); result.down += 1 }
                    return
                }
                // この端末で編集されている → 復活させる
                if let v = files[purgePath(id)] { try await remote.remove(purgePath(id), version: v) }
                purged.remove(id)
                forget(id)
            }
        }

        // 3. ノート
        let ids = Set(local.syncIDs()).union(files.keys.compactMap { id($0, prefix: "posts/", suffix: ".md.enc") })
        for id in ids {
            try await guarded {
                if purged.contains(id) || state.purges.contains(id.uuidString) { return }
                let b = state.notes[id.uuidString]
                guard let n = local.syncNote(id) else {
                    guard let v = files[notePath(id)] else { return }
                    let r = try await readNote(id, v)
                    if local.syncNote(id) != nil || state.purges.contains(id.uuidString) { return }
                    local.syncAdd(r); remember(id, v, SyncText.canonical(r)); result.down += 1
                    return
                }
                let text = SyncText.canonical(n)
                guard let v = files[notePath(id)] else {
                    if SyncText.isBlank(n) && b == nil { return } // 起動時に自動で作られる空ノートは送らない
                    try await upload(id, text, nil); result.up += 1
                    return
                }
                if let b = b, b.v != v, b.old.contains(v) { return } // 反映前の古い一覧。次回に回す
                let localChanged = b == nil || SyncText.hash(text) != b!.h
                let remoteChanged = b == nil || b!.v != v
                if !remoteChanged {
                    if localChanged { try await upload(id, text, v); result.up += 1 }
                    return
                }
                let r = try await readNote(id, v), rText = SyncText.canonical(r)
                if rText == text { remember(id, v, text); return }
                if !localChanged {
                    if local.syncReplace(r, expected: text) { remember(id, v, rText); result.down += 1 }
                    return
                }
                let localWins = SyncText.seconds(n.updated) > SyncText.seconds(r.updated)
                let loser = localWins ? r : n, winner = localWins ? n : r
                func content(_ x: Note) -> String {
                    SyncText.canonical(Note(id: id, title: x.title, body: x.body, created: .distantPast, updated: .distantPast))
                }
                let keepCopy = !SyncText.isBlank(loser) && content(loser) != content(winner)
                if localWins { try await upload(id, text, v) }
                else if local.syncReplace(r, expected: text) { remember(id, v, rText) }
                else { return }
                if keepCopy {
                    var copy = loser
                    copy.id = UUID()
                    let t = loser.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    copy.title = (t.isEmpty ? "無題のノート" : t) + "（競合コピー）"
                    local.syncAdd(copy)
                    result.conflicts += 1
                    try await upload(copy.id, SyncText.canonical(copy), nil)
                }
                if localWins { result.up += 1 } else { result.down += 1 }
            }
        }

        // 4. 本文から参照されている画像。中身は変わらないので、無い側へ写すだけ
        let names = Set(local.syncIDs().compactMap { local.syncNote($0) }.flatMap { SyncText.imageNames($0.body) })
        for name in names {
            try await guarded {
                let path = imagePath(name), have = local.syncHasImage(name)
                if have, files[path] == nil {
                    if let d = local.syncReadImage(name) {
                        _ = try await remote.put(path, try SyncCrypto.seal(key, path, d), version: nil)
                    } else { result.skipped += 1 }
                } else if !have, let v = files[path] {
                    try local.syncWriteImage(name, try SyncCrypto.open(key, path, try await remote.get(path, version: v)))
                }
            }
        }
        return result
    }
}
