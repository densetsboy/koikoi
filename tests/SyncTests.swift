import Foundation
import CryptoKit

// swiftc -parse-as-library Shared/Note.swift Shared/NoteStore.swift Shared/SyncEngine.swift tests/SyncTests.swift -o /tmp/t && /tmp/t tests/vectors.json
// tests/sync.test.js と同じ場面を Swift 側で確かめる

final class FakeRemote: SyncRemote {
    var files: [String: String] = [:], blobs: [String: Data] = [:], n = 0, puts = 0
    var stale: [String: String]?
    var before: (() async -> Void)?
    func list() async throws -> [String: String] { stale ?? files }
    func get(_ path: String, version: String) async throws -> Data { blobs[version]! }
    func put(_ path: String, _ data: Data, version: String?) async throws -> String {
        if let b = before { before = nil; await b() }
        guard files[path] == version else { throw SyncError.conflict }
        n += 1; puts += 1
        files[path] = "v\(n)"; blobs["v\(n)"] = data
        return "v\(n)"
    }
    func remove(_ path: String, version: String) async throws {
        guard files[path] == version else { throw SyncError.conflict }
        files[path] = nil
    }
}

@MainActor final class Device: SyncLocal {
    var notes: [UUID: Note] = [:], images: [String: Data] = [:]
    let state = SyncState(), remote: FakeRemote, key: SymmetricKey
    init(_ r: FakeRemote, _ k: SymmetricKey) { remote = r; key = k }
    func syncIDs() -> [UUID] { Array(notes.keys) }
    func syncNote(_ id: UUID) -> Note? { notes[id] }
    func syncReplace(_ n: Note, expected: String) -> Bool {
        guard let c = notes[n.id], SyncText.canonical(c) == expected else { return false }
        notes[n.id] = n; return true
    }
    func syncAdd(_ n: Note) { notes[n.id] = n }
    func syncRemove(_ id: UUID, expected: String) -> Bool {
        guard let c = notes[id], SyncText.canonical(c) == expected else { return false }
        notes[id] = nil; return true
    }
    func syncHasImage(_ name: String) -> Bool { images[name] != nil }
    func syncReadImage(_ name: String) -> Data? { images[name] }
    func syncWriteImage(_ name: String, _ data: Data) throws { images[name] = data }
    @discardableResult func sync() async throws -> SyncResult {
        try await SyncEngine.syncOnce(local: self, remote: remote, key: key, state: state)
    }
    @discardableResult func write(_ body: String, _ min: Double = 0, _ id: UUID = UUID()) -> UUID {
        var n = notes[id] ?? Note(id: id, title: "t")
        n.body = body; n.updated = Date(timeIntervalSince1970: 1_767_225_600 + min * 60)
        notes[id] = n; return id
    }
    func purge(_ id: UUID) { notes[id] = nil; state.purges.append(id.uuidString) }
    var bodies: [String] { notes.values.map(\.body).sorted() }
}

@main @MainActor struct SyncTests {
    static var failures = 0
    static func check(_ ok: Bool, _ name: String) {
        print(ok ? "ok" : "NOT OK", name); if !ok { failures += 1 }
    }
    static func pair() async throws -> (FakeRemote, Device, Device) {
        let r = FakeRemote(), v = try await SyncCrypto.openVault(r, passphrase: "ひみつの合言葉です123")
        return (r, Device(r, v.key), Device(r, v.key))
    }

    static func hex<S: Sequence>(_ b: S) -> String where S.Element == UInt8 { b.map { String(format: "%02x", $0) }.joined() }

    static func main() async throws {
        setvbuf(stdout, nil, _IONBF, 0) // 途中で落ちても、そこまでの結果を残す
        do {
            let (r, a, b) = try await pair()
            let id = a.write("一\n\n---\n二: 三\n", 1)
            try await a.sync(); try await b.sync()
            check(b.notes[id]?.body == "一\n\n---\n二: 三\n", "作成が届く")
            b.write("編集", 2, id); try await b.sync(); try await a.sync()
            check(a.notes[id]?.body == "編集", "編集が届く")
            let n = r.puts; try await a.sync(); try await b.sync()
            check(r.puts == n, "変化がなければ書き込まない")
        }
        for (ma, mb) in [(5.0, 3.0), (3, 5), (4, 4)] {
            let (_, a, b) = try await pair()
            let id = a.write("元", 1); try await a.sync(); try await b.sync()
            a.write("A", ma, id); b.write("B", mb, id)
            try await a.sync(); try await b.sync(); try await a.sync()
            check(a.bodies == ["A", "B"] && b.bodies == ["A", "B"], "競合で両方残る \(ma)/\(mb)")
            check(a.notes[id]?.body == (ma >= mb ? "A" : "B") && SyncText.canonical(b.notes[id]!) == SyncText.canonical(a.notes[id]!), "新しい方を採る \(ma)/\(mb)")
        }
        do {
            let (r, a, b) = try await pair()
            let id = a.write("x", 1); try await a.sync(); try await b.sync()
            a.purge(id); try await a.sync(); try await b.sync(); try await a.sync(); try await b.sync()
            check(a.notes.isEmpty && b.notes.isEmpty && !r.files.keys.contains { $0.hasPrefix("posts/") }, "完全な削除が伝わる")
        }
        for purgeFirst in [true, false] {
            let (_, a, b) = try await pair()
            let id = a.write("x", 1); try await a.sync(); try await b.sync()
            a.purge(id); b.write("大事", 2, id)
            if purgeFirst { try await a.sync(); try await b.sync() } else { try await b.sync(); try await a.sync() }
            try await a.sync(); try await b.sync(); try await a.sync()
            check(a.notes[id]?.body == "大事" && b.notes[id]?.body == "大事", "削除より編集を残す \(purgeFirst)")
        }
        do {
            let (r, a, b) = try await pair()
            let id = a.write("x", 1); try await a.sync(); try await b.sync()
            a.notes = [:]; try await a.sync()
            check(a.notes[id]?.body == "x", "端末のデータが消えても戻る")
            for k in r.files.keys where k.hasPrefix("posts/") { r.files[k] = nil }
            try await b.sync(); try await a.sync()
            check(a.notes[id]?.body == "x" && b.notes[id]?.body == "x", "保存先が消えても端末は消さない")
        }
        do {
            let (r, a, _) = try await pair()
            let id = a.write("1", 1); try await a.sync()
            let old = r.files
            a.write("2", 2, id); try await a.sync()
            r.stale = old; try await a.sync()
            check(a.notes[id]?.body == "2", "古い一覧で巻き戻さない")
        }
        do {
            let (r, a, b) = try await pair()
            let id = a.write("1", 1)
            r.before = { await MainActor.run { _ = a.write("12", 2, id) } }
            try await a.sync(); check(a.notes[id]?.body == "12", "送信中の入力を失わない")
            try await a.sync(); try await b.sync(); check(b.notes[id]?.body == "12", "送信中の入力も次に届く")
        }
        do {
            let (_, a, b) = try await pair()
            a.images = ["A-1.png": Data("p".utf8), "img_x": Data("j".utf8)]
            a.write("![i](images/A-1.png)\n![i](img_x)\n![p](images/../../x)", 1)
            try await a.sync(); try await b.sync()
            check(b.images == a.images, "画像が届く")
            check(SyncText.imageNames("![p](images/../x) ![p](images/.hid) ![q](images/a/b)").isEmpty, "危険な名前を無視")
        }
        do {
            let (r, _, _) = try await pair()
            var code: SyncError.Code?
            do { _ = try await SyncCrypto.openVault(r, passphrase: "ちがう合言葉です123") } catch let e as SyncError { code = e.code }
            check(code == .passphrase, "合言葉の誤りを検出")
        }
        do {
            let v = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! [String: Any]
            let s = { (k: String) in v[k] as! String }
            let norm = hex(SyncCrypto.normalized(s("passphrase")).utf8)
            check(norm == s("normalizedHex"), "合言葉の正規化が Web 版と同じ (\(norm))")
            let raw = try SyncCrypto.deriveKey(s("normalized"), salt: Data(base64Encoded: s("salt"))!, iterations: v["iterations"] as! Int)
            check(raw.withUnsafeBytes { hex($0) } == s("keyHex"), "合言葉から作る鍵が Web 版と同じ")
            let key = try SyncCrypto.deriveKey(s("passphrase"), salt: Data(base64Encoded: s("salt"))!, iterations: v["iterations"] as! Int)
            let sealed = Data(base64Encoded: s("sealed"))!
            let text = String(decoding: try SyncCrypto.open(key, s("path"), sealed), as: UTF8.self)
            check(text == s("text"), "Web 版が暗号化したものを読める")
            check(SyncText.canonical(NoteStore.decode(text)!) == text, "保存形式が一致する")
            let again = try SyncCrypto.seal(key, s("path"), Data(text.utf8), nonce: .init(data: sealed.prefix(12)))
            check(again == sealed, "Web 版と同じ暗号文になる")
        }
        print(failures == 0 ? "all passed" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
