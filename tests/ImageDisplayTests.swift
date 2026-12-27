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
            print("info \(label): NSImage(contentsOfFile:) =", NSImage(contentsOfFile: url.path) != nil)
            model.objectWillChange.send()
            print("info \(label): 通知だけで再描画 =", showsRed(view))
            model.revision += 1
            check(showsRed(view), "\(label): 届いたら表示される")
        }
        exit(failures == 0 ? 0 : 1)
    }
}
