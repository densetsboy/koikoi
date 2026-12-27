import SwiftUI

enum MDBlock {
    case h1(String), h2(String), h3(String)
    case paragraph(String), bullets([String]), numbers([String])
    case quote(String), code(String), rule
    case image(String, String)

    @ViewBuilder func view(scheme: ColorScheme, imagesURL: URL) -> some View {
        switch self {
        case .h1(let s):
            inlineText(s).font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.text(scheme)).padding(.top, 10)
        case .h2(let s):
            inlineText(s).font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.text(scheme)).padding(.top, 14)
        case .h3(let s):
            inlineText(s).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text(scheme)).padding(.top, 8)
        case .paragraph(let s):
            inlineText(s).font(.system(size: 15))
                .foregroundStyle(Theme.text(scheme)).lineSpacing(7)
        case .bullets(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•").font(.system(size: 15)).foregroundStyle(Theme.sub(scheme))
                        inlineText(it).font(.system(size: 15))
                            .foregroundStyle(Theme.text(scheme)).lineSpacing(6)
                    }
                }
            }
        case .numbers(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(i + 1).").font(.system(size: 14)).foregroundStyle(Theme.sub(scheme))
                        inlineText(it).font(.system(size: 15))
                            .foregroundStyle(Theme.text(scheme)).lineSpacing(6)
                    }
                }
            }
        case .quote(let s):
            HStack(spacing: 10) {
                Rectangle().fill(Theme.border(scheme)).frame(width: 3)
                inlineText(s).font(.system(size: 15))
                    .foregroundStyle(Theme.sub(scheme)).lineSpacing(6)
            }.padding(.vertical, 2)
        case .code(let s):
            Text(s)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.text(scheme))
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.code(scheme)))
        case .rule:
            Rectangle().fill(Theme.border(scheme)).frame(height: 1).padding(.vertical, 6)
        case .image(let alt, let path):
            // Web 版の画像は拡張子の無い名前で届くので、ファイル名ではなく中身から形式を判定する
            if let data = try? Data(contentsOf: imagesURL.appendingPathComponent((path as NSString).lastPathComponent)),
               let img = PlatformImage(data: data) {
                #if os(macOS)
                Image(nsImage: img).resizable().scaledToFit().frame(maxWidth: 600).cornerRadius(8)
                #else
                Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: 600).cornerRadius(8)
                #endif
            } else {
                Text(alt.isEmpty ? "画像" : alt)
                    .font(.system(size: 12)).foregroundStyle(Theme.sub(scheme))
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.code(scheme)))
            }
        }
    }

    private func inlineText(_ s: String) -> Text {
        if let a = try? AttributedString(
            markdown: s,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(a)
        }
        return Text(s)
    }
}

enum Markdown {
    static func parse(_ src: String) -> [MDBlock] {
        var out: [MDBlock] = []
        let lines = src.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let raw = lines[i]
            if raw.hasPrefix("```") {
                var code: [String] = []
                i += 1
                while i < lines.count && !lines[i].hasPrefix("```") { code.append(lines[i]); i += 1 }
                i += 1
                out.append(.code(code.joined(separator: "\n")))
                continue
            }
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { i += 1; continue }
            if t.hasPrefix("!["), let close = t.firstIndex(of: "]"),
               t.index(after: close) < t.endIndex, t[t.index(after: close)] == "(",
               t.hasSuffix(")") {
                let alt = String(t[t.index(t.startIndex, offsetBy: 2)..<close])
                let pathStart = t.index(close, offsetBy: 2)
                let path = String(t[pathStart..<t.index(before: t.endIndex)])
                out.append(.image(alt, path)); i += 1; continue
            }
            if t.hasPrefix("### ") { out.append(.h3(String(t.dropFirst(4)))); i += 1; continue }
            if t.hasPrefix("## ")  { out.append(.h2(String(t.dropFirst(3)))); i += 1; continue }
            if t.hasPrefix("# ")   { out.append(.h1(String(t.dropFirst(2)))); i += 1; continue }
            if t == "---" || t == "***" { out.append(.rule); i += 1; continue }
            if t.hasPrefix("> ")   { out.append(.quote(String(t.dropFirst(2)))); i += 1; continue }
            if t.hasPrefix("- ") || t.hasPrefix("* ") {
                var items: [String] = []
                while i < lines.count {
                    let l = lines[i].trimmingCharacters(in: .whitespaces)
                    if l.hasPrefix("- ") || l.hasPrefix("* ") { items.append(String(l.dropFirst(2))); i += 1 }
                    else { break }
                }
                out.append(.bullets(items)); continue
            }
            if t.range(of: #"^\d+\.\s"#, options: .regularExpression) != nil {
                var items: [String] = []
                while i < lines.count {
                    let l = lines[i].trimmingCharacters(in: .whitespaces)
                    if l.range(of: #"^\d+\.\s"#, options: .regularExpression) != nil {
                        items.append(l.replacingOccurrences(
                            of: #"^\d+\.\s"#, with: "", options: .regularExpression))
                        i += 1
                    } else { break }
                }
                out.append(.numbers(items)); continue
            }
            out.append(.paragraph(t)); i += 1
        }
        return out
    }
}

struct MarkdownView: View {
    let text: String
    let imagesURL: URL
    /// 画像が後から届いたことを伝える番号。本文が同じでも、変われば描き直す
    var imagesRevision = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                let blocks = Markdown.parse(text)
                if blocks.isEmpty {
                    Text("プレビューはここに表示されます")
                        .font(.system(size: 13)).foregroundStyle(Theme.sub(scheme))
                }
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                    b.view(scheme: scheme, imagesURL: imagesURL)
                }
            }
            .frame(maxWidth: 700, alignment: .leading)
            .padding(.horizontal, 42).padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}
