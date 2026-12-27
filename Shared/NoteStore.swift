import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

#if os(macOS)
typealias PlatformImage = NSImage
#else
typealias PlatformImage = UIImage
#endif

enum EditorMode: String, CaseIterable {
    case edit = "編集", split = "分割", preview = "プレビュー"
}

final class NoteStore: ObservableObject {
    @Published var notes: [Note] = [] {
        didSet {
            if suppress { return }
            scheduleSave()
            if !syncing { onUserChange?() }
        }
    }
    @Published var selectedID: UUID?
    @Published var imagesRevision = 0 // 同期で画像が届くたびに増える
    @Published var query: String = ""
    @Published var mode: EditorMode = .split
    @Published var showTrash: Bool = false
    @Published var selectedTag: String? = nil

    /// 同期へ知らせるためのフック。SyncManager が設定する
    var onUserChange: (() -> Void)?
    var onPurge: ((UUID) -> Void)?
    private var syncing = false

    private var suppress = false
    private var saveWork: DispatchWorkItem?
    private let fm = FileManager.default
    let rootURL: URL

    init() {
        #if os(macOS)
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        #else
        let base = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        #endif

        let newRoot = base.appendingPathComponent("koikoi", isDirectory: true)
        let oldRoot = base.appendingPathComponent("BlackNote", isDirectory: true)
        if fm.fileExists(atPath: oldRoot.path) && !fm.fileExists(atPath: newRoot.path) {
            try? fm.moveItem(at: oldRoot, to: newRoot)
        }
        rootURL = newRoot

        try? fm.createDirectory(at: rootURL.appendingPathComponent("posts", isDirectory: true),
                                withIntermediateDirectories: true)
        try? fm.createDirectory(at: rootURL.appendingPathComponent("images", isDirectory: true),
                                withIntermediateDirectories: true)
        load()
        if notes.filter({ !$0.isDeleted }).isEmpty { createNote() }
        selectedID = filtered.first?.id
    }

    var postsURL: URL { rootURL.appendingPathComponent("posts", isDirectory: true) }
    var imagesURL: URL { rootURL.appendingPathComponent("images", isDirectory: true) }

    var filtered: [Note] {
        notes
            .filter { $0.isDeleted == showTrash }
            .filter { selectedTag == nil || $0.tags.contains(selectedTag!) }
            .filter {
                query.isEmpty
                || $0.title.localizedCaseInsensitiveContains(query)
                || $0.body.localizedCaseInsensitiveContains(query)
            }
            .sorted { $0.updated > $1.updated }
    }

    var selected: Note? { notes.first { $0.id == selectedID } }

    var allTags: [String] {
        Array(Set(notes.filter { !$0.isDeleted }.flatMap { $0.tags })).sorted()
    }

    func createNote() {
        let n = Note()
        notes.insert(n, at: 0)
        selectedID = n.id
        showTrash = false
        selectedTag = nil
        saveNow()
    }

    func update(id: UUID, title: String? = nil, body: String? = nil) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        // 入力欄は中身が同じでも書き戻してくることがある。更新日時を動かすと同期で「編集」と誤認する
        if title ?? notes[i].title == notes[i].title && body ?? notes[i].body == notes[i].body { return }
        if let t = title { notes[i].title = t }
        if let b = body { notes[i].body = b }
        notes[i].updated = Date()
    }

    func toggleTrash(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].isDeleted.toggle()
        notes[i].updated = Date()
    }

    func purge(_ id: UUID) {
        notes.removeAll { $0.id == id }
        removeFile(id)
        onPurge?(id)
        if selectedID == id { selectedID = filtered.first?.id }
    }

    func removeFile(_ id: UUID) {
        try? fm.removeItem(at: postsURL.appendingPathComponent("\(id.uuidString).md"))
    }

    /// 同期で受け取った変更を反映する（送り返しの予約はしない）
    func applySync(_ change: () -> Void) {
        syncing = true
        change()
        syncing = false
    }

    func addTag(_ tag: String, to id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        let t = tag.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !notes[i].tags.contains(t) else { return }
        notes[i].tags.append(t)
        notes[i].updated = Date()
    }

    func removeTag(_ tag: String, from id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].tags.removeAll { $0 == tag }
        notes[i].updated = Date()
    }

    #if os(macOS)
    func addImage(from url: URL) -> String? {
        let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension
        let name = "\(UUID().uuidString).\(ext)"
        do { try fm.copyItem(at: url, to: imagesURL.appendingPathComponent(name)); return name }
        catch { return nil }
    }
    #else
    func addImage(data: Data, ext: String = "png") -> String? {
        let name = "\(UUID().uuidString).\(ext)"
        do { try data.write(to: imagesURL.appendingPathComponent(name)); return name }
        catch { return nil }
    }
    #endif

    func insertImage(noteID: UUID, imageName: String) {
        guard let i = notes.firstIndex(where: { $0.id == noteID }) else { return }
        notes[i].body += "\n\n![image](images/\(imageName))\n"
        notes[i].updated = Date()
    }

    func load() {
        suppress = true
        defer { suppress = false }
        var result: [Note] = []
        let files = (try? fm.contentsOfDirectory(at: postsURL, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension.lowercased() == "md" {
            if let text = try? String(contentsOf: f, encoding: .utf8),
               let n = Self.decode(text) { result.append(n) }
        }
        notes = result
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveAll() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    func saveNow() { saveWork?.cancel(); saveAll() }

    private func saveAll() {
        for n in notes {
            let url = postsURL.appendingPathComponent("\(n.id.uuidString).md")
            try? Self.encode(n).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    static func encode(_ n: Note) -> String {
        let iso = ISO8601DateFormatter()
        let title = n.title.replacingOccurrences(of: "\n", with: " ")
        return """
        ---
        id: \(n.id.uuidString)
        title: \(title)
        tags: \(n.tags.joined(separator: ","))
        created: \(iso.string(from: n.created))
        updated: \(iso.string(from: n.updated))
        deleted: \(n.isDeleted)
        ---

        \(n.body)
        """
    }

    static func decode(_ text: String) -> Note? {
        let t = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard t.hasPrefix("---\n") else { return Note(body: t) }
        let start = t.index(t.startIndex, offsetBy: 4)
        guard let end = t.range(of: "\n---\n", range: start..<t.endIndex) else { return Note(body: t) }
        let head = String(t[start..<end.lowerBound])
        // encode が frontmatter の後に入れる空行1つを取り除く
        var body = String(t[end.upperBound...])
        if body.hasPrefix("\n") { body.removeFirst() }
        let iso = ISO8601DateFormatter()

        var dict: [String: String] = [:]
        for line in head.split(separator: "\n") {
            let kv = line.split(separator: ":", maxSplits: 1).map(String.init)
            if kv.count == 2 {
                dict[kv[0].trimmingCharacters(in: .whitespaces)] =
                    kv[1].trimmingCharacters(in: .whitespaces)
            }
        }

        var n = Note()
        if let s = dict["id"], let u = UUID(uuidString: s) { n.id = u }
        n.title = dict["title"] ?? ""
        n.tags = (dict["tags"] ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let s = dict["created"], let d = iso.date(from: s) { n.created = d }
        if let s = dict["updated"], let d = iso.date(from: s) { n.updated = d }
        n.isDeleted = (dict["deleted"] ?? "false").lowercased() == "true"
        n.body = body
        return n
    }

    static func xLength(_ s: String) -> Int {
        s.unicodeScalars.reduce(0) { $0 + ($1.isASCII ? 1 : 2) }
    }

    static func trimToX(_ s: String, limit: Int = 280) -> String {
        var out = ""; var n = 0
        for ch in s {
            let w = ch.isASCII ? 1 : 2
            if n + w > limit - 1 { return out.trimmingCharacters(in: .whitespaces) + "…" }
            out.append(ch); n += w
        }
        return out
    }

    static func forX(_ n: Note) -> String {
        let title = n.displayTitle
        let body = n.body.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimToX(body.isEmpty ? title : title + "\n\n" + body)
    }

    static func threadParts(_ n: Note, limit: Int = 280) -> [String] {
        let body = n.body.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = n.displayTitle
        let full = body.isEmpty ? title : title + "\n\n" + body
        if full.reduce(0, { $0 + ($1.isASCII ? 1 : 2) }) <= limit { return [full] }
        // "1/N " の分を先に差し引いて分割する。N の桁数が想定を超えたら桁を増やしてやり直す
        var digits = 1
        while true {
            let room = limit - (digits * 2 + 2)
            var parts: [String] = []; var current = ""; var currentWeight = 0
            for ch in full {
                let w = ch.isASCII ? 1 : 2
                if currentWeight + w > room { parts.append(current); current = ""; currentWeight = 0 }
                current.append(ch); currentWeight += w
            }
            if !current.isEmpty { parts.append(current) }
            let total = parts.count
            if String(total).count <= digits {
                return parts.enumerated().map { i, p in "\(i+1)/\(total) \(p)" }
            }
            digits += 1
        }
    }

    func copyToPasteboard(_ s: String) {
        #if os(macOS)
        let pb = NSPasteboard.general
        pb.clearContents(); pb.setString(s, forType: .string)
        #else
        UIPasteboard.general.string = s
        #endif
    }

    func copyTitle() { if let n = selected { copyToPasteboard(n.displayTitle) } }
    func copyBody() { if let n = selected { copyToPasteboard(n.body) } }
    func copyForX() { if let n = selected { copyToPasteboard(Self.forX(n)) } }
    func copyThread() {
        guard let n = selected else { return }
        copyToPasteboard(Self.threadParts(n).joined(separator: "\n\n---\n\n"))
    }

    static func exportData(_ notes: [Note]) -> Data? {
        let iso = ISO8601DateFormatter()
        let arr: [[String: Any]] = notes.map { n in
            ["id": n.id.uuidString, "title": n.title, "body": n.body, "tags": n.tags,
             "created": iso.string(from: n.created), "updated": iso.string(from: n.updated),
             "deleted": n.isDeleted]
        }
        let obj: [String: Any] = ["app": "koikoi", "version": 2, "notes": arr]
        return try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
    }

    func importJSONData(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["notes"] as? [[String: Any]] else { return }
        let iso = ISO8601DateFormatter()
        for d in arr {
            guard let idStr = d["id"] as? String, let id = UUID(uuidString: idStr) else { continue }
            let updated = (d["updated"] as? String).flatMap { iso.date(from: $0) } ?? Date()
            let incoming = Note(
                id: id,
                title: d["title"] as? String ?? "",
                body: d["body"] as? String ?? "",
                tags: d["tags"] as? [String] ?? [],
                created: (d["created"] as? String).flatMap { iso.date(from: $0) } ?? Date(),
                updated: updated,
                isDeleted: d["deleted"] as? Bool ?? false
            )
            if let i = notes.firstIndex(where: { $0.id == id }) {
                if updated > notes[i].updated { notes[i] = incoming }
            } else { notes.append(incoming) }
        }
        saveNow()
    }

    #if os(macOS)
    func exportCurrent() {
        guard let n = selected else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(n.displayTitle).md"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            try? Self.encode(n).write(to: url, atomically: true, encoding: .utf8)
        }
    }
    func exportAllJSON() {
        guard let data = Self.exportData(notes) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "koikoi-export.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url { try? data.write(to: url) }
    }
    func importJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }
        importJSONData(data)
    }
    #endif
}
