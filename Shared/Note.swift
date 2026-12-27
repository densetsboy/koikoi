import Foundation

struct Note: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var body: String
    var tags: [String]
    var created: Date
    var updated: Date
    var isDeleted: Bool

    init(id: UUID = UUID(), title: String = "", body: String = "",
         tags: [String] = [], created: Date = Date(),
         updated: Date = Date(), isDeleted: Bool = false) {
        self.id = id; self.title = title; self.body = body
        self.tags = tags; self.created = created
        self.updated = updated; self.isDeleted = isDeleted
    }

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        let first = body.split(separator: "\n", omittingEmptySubsequences: true)
            .first.map(String.init) ?? ""
        let s = first.replacingOccurrences(of: "#", with: "")
            .trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? "無題のノート" : String(s.prefix(40))
    }

    var excerpt: String {
        let plain = body.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return String(plain.prefix(70))
    }
}
