import SwiftUI

enum MDBlock {
    case h1(String), h2(String), h3(String)
    case paragraph(String), bullets([String]), numbers([String])
    case quote(String), code(String), rule
    /// 代替テキスト、パス、表示サイズ（本文の幅に対する%）、本文の何行目か、その行の文字
    case image(String, String, size: Int?, line: Int, original: String)

    @ViewBuilder func view(scheme: ColorScheme, imagesURL: URL, width: CGFloat = 0,
                           onResize: ((Int, String, Int) -> Void)? = nil) -> some View {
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
        case .image(let alt, let path, let size, let line, let original):
            if let img = PlatformImage(contentsOfFile:
                imagesURL.appendingPathComponent((path as NSString).lastPathComponent).path) {
                SizedImage(image: img, size: size, line: line, original: original,
                           width: width, onResize: onResize)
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

/// 画像と、その上の大きさのスライダー。動かす間は表示だけを変え、離したときに1回だけ知らせる
private struct SizedImage: View {
    let image: PlatformImage
    let size: Int?
    let line: Int
    let original: String
    let width: CGFloat
    let onResize: ((Int, String, Int) -> Void)?
    @Environment(\.colorScheme) private var scheme
    @State private var moving: (size: Int, line: Int, original: String)?
    @State private var editing = false

    private var picture: Image {
        #if os(macOS)
        Image(nsImage: image)
        #else
        Image(uiImage: image)
        #endif
    }

    var body: some View {
        let shown = moving?.size ?? size
        VStack(alignment: .leading, spacing: 4) {
            // 画像の下に置くと、動かす間にスライダーの位置がずれる
            if onResize != nil {
                HStack(spacing: 10) {
                    Slider(value: Binding(
                        get: { Double(shown ?? 100) },
                        set: { v in
                            // 本文が同期で変わっても、操作を始めたときの行に対して書く
                            moving = (Int((v / 5).rounded()) * 5, moving?.line ?? line, moving?.original ?? original)
                            if !editing { commit() } // キーボードでの操作
                        }), in: 10...100) { Text("画像の大きさ") } onEditingChanged: { on in
                            editing = on
                            if !on { commit() }
                        }
                        .labelsHidden().frame(maxWidth: 260)
                    Text("\(shown ?? 100)%").font(.system(size: 12)).monospacedDigit()
                        .foregroundStyle(Theme.sub(scheme))
                }
            }
            if let shown, width > 0 {
                picture.resizable().scaledToFit()
                    .frame(width: width * CGFloat(shown) / 100).cornerRadius(8)
            } else {
                picture.resizable().scaledToFit().frame(maxWidth: 600).cornerRadius(8)
            }
        }
    }

    private func commit() {
        guard let m = moving else { return }
        moving = nil
        if m.size != size ?? 100 { onResize?(m.line, m.original, m.size) }
    }
}

enum Markdown {
    /// 表示サイズは画像行の [ ] の末尾に「|50」の形で書く（本文の幅に対する%。PWA/app.js と同じ規則）
    static func imageSize(_ text: String) -> (alt: String, size: Int?) {
        guard let r = text.range(of: #"\|([1-9][0-9]|100)$"#, options: .regularExpression) else { return (text, nil) }
        return (String(text[..<r.lowerBound]), Int(text[r].dropFirst()))
    }

    /// 画像行のサイズだけを書き換えた本文を返す。その行が描画したときと変わっていれば nil
    static func setImageSize(in body: String, line: Int, original: String, size: Int) -> String? {
        // \r\n は Swift では1文字なので、改行はスカラー単位で分ける
        var lines = body.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
        guard (10...100).contains(size), lines.indices.contains(line) else { return nil }
        let cr = lines[line].unicodeScalars.last == "\r"
        let text = cr ? String(lines[line].dropLast()) : lines[line]
        guard text == original, let open = text.range(of: "!["),
              let close = text[open.upperBound...].firstIndex(of: "]") else { return nil }
        let old = imageSize(String(text[open.upperBound..<close]))
        guard old.size != size else { return nil }
        lines[line] = "\(text[..<open.upperBound])\(old.alt)|\(size)\(text[close...])\(cr ? "\r" : "")"
        return lines.joined(separator: "\n")
    }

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
                let (alt, size) = imageSize(String(t[t.index(t.startIndex, offsetBy: 2)..<close]))
                let pathStart = t.index(close, offsetBy: 2)
                let path = String(t[pathStart..<t.index(before: t.endIndex)])
                out.append(.image(alt, path, size: size, line: i, original: raw)); i += 1; continue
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

extension NoteStore {
    /// 画像の表示サイズを本文の画像行に書く（画像のファイルは変えない）
    func resizeImage(noteID: UUID, line: Int, original: String, size: Int) {
        guard let n = notes.first(where: { $0.id == noteID }),
              let body = Markdown.setImageSize(in: n.body, line: line, original: original, size: size) else { return }
        update(id: noteID, body: body)
    }
}

struct MarkdownView: View {
    let text: String
    let imagesURL: URL
    /// 画像が後から届いたことを伝える番号。本文が同じでも、変われば描き直す
    var imagesRevision = 0
    /// 画像の大きさを変えたとき（行番号、元の行、%）。nil ならスライダーを出さない
    var onResize: ((Int, String, Int) -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    @State private var outerWidth: CGFloat = 0

    #if os(macOS)
    private let margin: CGFloat = 42
    #else
    private let margin: CGFloat = 20
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                let blocks = Markdown.parse(text)
                if blocks.isEmpty {
                    Text("プレビューはここに表示されます")
                        .font(.system(size: 13)).foregroundStyle(Theme.sub(scheme))
                }
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                    b.view(scheme: scheme, imagesURL: imagesURL,
                           width: min(700, max(0, outerWidth - margin * 2)), onResize: onResize)
                }
            }
            .frame(maxWidth: 700, alignment: .leading)
            .padding(.horizontal, margin).padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(GeometryReader { g in
            Color.clear.onAppear { outerWidth = g.size.width }
                .onChange(of: g.size.width) { outerWidth = $0 }
        })
    }
}
