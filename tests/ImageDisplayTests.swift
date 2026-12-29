import SwiftUI
import AppKit

// macOS 専用。同期で後から届いた画像が、本文を触らなくても表示されることを確かめる
// swiftc -parse-as-library Shared/{Note,NoteStore,SyncEngine,Theme,MarkdownView}.swift tests/ImageDisplayTests.swift -o /tmp/i && /tmp/i

final class Model: ObservableObject { @Published var revision = 0 }

struct Host: View {
    @ObservedObject var model: Model
    let folder: URL
    let text: String
    var body: some View { MarkdownView(text: text, imagesURL: folder, imagesRevision: model.revision) }
}

@main @MainActor struct ImageDisplayTests {
    static var failures = 0
    static func check(_ ok: Bool, _ name: String) { print(ok ? "ok" : "NOT OK", name); if !ok { failures += 1 } }

    static func redImage(_ type: NSBitmapImageRep.FileType) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 200, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 200, height: 200).fill()
        NSGraphicsContext.current = nil
        return rep.representation(using: type, properties: [:])!
    }
    static func showsRed(_ v: NSView) -> Bool {
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        v.layoutSubtreeIfNeeded()
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        for x in stride(from: 0, to: rep.pixelsWide, by: 8) {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 8) {
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   c.redComponent > 0.8, c.greenComponent < 0.3, c.blueComponent < 0.3 { return true }
            }
        }
        return false
    }

    static func redWidth(_ v: NSView) -> Int {
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        v.layoutSubtreeIfNeeded()
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        var xs: [Int] = []
        for x in 0..<rep.pixelsWide {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 8) {
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   c.redComponent > 0.8, c.greenComponent < 0.3, c.blueComponent < 0.3 { xs.append(x); break }
            }
        }
        guard let a = xs.first, let b = xs.last else { return 0 }
        return (b - a + 1) * Int(v.bounds.width) / rep.pixelsWide
    }

    static func main() throws {
        setvbuf(stdout, nil, _IONBF, 0)
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // Web 版の画像は拡張子の無い img_xxx という名前で届く
        for (label, type) in [("JPEG", NSBitmapImageRep.FileType.jpeg), ("PNG", .png)] {
            let name = "img_\(label.lowercased())"
            let model = Model()
            let view = NSHostingView(rootView: Host(model: model, folder: folder, text: "前\n\n![image](\(name))\n"))
            view.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = view
            check(!showsRed(view), "\(label): 届く前は表示されない")
            let url = folder.appendingPathComponent(name)
            try redImage(type).write(to: url)
            model.revision += 1
            check(showsRed(view), "\(label): 届いたら表示される")
        }

        // 表示サイズ: 本文の列（800 - 余白 84 → 700 まで）に対する割合で描かれる
        for (text, expected) in [("image|50", 350), ("image|10", 70), ("image", 600), ("image|5", 600)] {
            let view = NSHostingView(rootView: Host(model: Model(), folder: folder, text: "![\(text)](img_png)"))
            view.frame = NSRect(x: 0, y: 0, width: 800, height: 700)
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = view
            let width = redWidth(view)
            check(abs(width - expected) <= 4, "\(text): 幅 \(expected)（実際 \(width)）")
        }

        // サイズの読み取り（PWA/app.js の imageSize と同じ結果）
        for (text, alt, size) in [("image|50", "image", 50), ("image|100", "image", 100), ("|10", "", 10), ("a|b|15", "a|b", 15),
                                  ("image", "image", nil), ("image|5", "image|5", nil), ("image|101", "image|101", nil),
                                  ("image|050", "image|050", nil), ("image|50px", "image|50px", nil),
                                  ("image|５０", "image|５０", nil)] as [(String, String, Int?)] {
            let r = Markdown.imageSize(text)
            check(r.alt == alt && r.size == size, "サイズの読み取り: \(text)")
        }
        // サイズの書き換えは、その行の数字だけ
        let body = "あ\r\n```\n![image](a.png)\n```\n  ![image](images/a.png) \r\n![image|50](images/a.png)\n末尾  "
        var lines: [(Int, String)] = []
        for case .image(_, _, _, let line, let original) in Markdown.parse(body) { lines.append((line, original)) }
        check(lines.map { $0.0 } == [4, 5], "コードブロックの中は対象にしない")
        if lines.count == 2 {
            let a = Markdown.setImageSize(in: body, line: 4, original: lines[0].1, size: 30)
            check(a.map { Array($0.utf8) } == Array(body.replacingOccurrences(of: "  ![image]", with: "  ![image|30]").utf8), "指定なしに足す")
            let b = Markdown.setImageSize(in: body, line: 5, original: lines[1].1, size: 100)
            check(b.map { Array($0.utf8) } == Array(body.replacingOccurrences(of: "|50", with: "|100").utf8), "数字だけ置き換える")
            check(Markdown.setImageSize(in: body, line: 5, original: lines[1].1, size: 50) == nil, "同じ値なら書かない")
            check(Markdown.setImageSize(in: "ず" + body, line: 5, original: "別の行", size: 30) == nil, "行が変わっていれば書かない")
            check(Markdown.setImageSize(in: "短い", line: 5, original: lines[1].1, size: 30) == nil, "行が無ければ書かない")
        }
        exit(failures == 0 ? 0 : 1)
    }
}
