import SwiftUI
import UniformTypeIdentifiers

struct MacContentView: View {
    @EnvironmentObject var store: NoteStore
    @Environment(\.colorScheme) private var scheme
    @AppStorage("appearance") private var appearance = "system"

    var body: some View {
        HStack(spacing: 0) {
            SidebarView().frame(width: 268)
            Rectangle().fill(Theme.border(scheme)).frame(width: 1)
            EditorView()
        }
        .background(KoikoiPond())
        .preferredColorScheme(appearance == "light" ? .light
                              : appearance == "dark" ? .dark : nil)
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.willTerminateNotification)) { _ in store.saveNow() }
    }
}

struct SidebarView: View {
    @EnvironmentObject var store: NoteStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(Theme.text(scheme)).frame(width: 8, height: 8)
                Text("koikoi").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text(scheme))
                Spacer()
                Button { store.createNote() } label: {
                    Image(systemName: "square.and.pencil").font(.system(size: 13))
                        .foregroundStyle(Theme.sub(scheme))
                }.buttonStyle(.plain).help("新規ノート (⌘N)")
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11))
                TextField("検索", text: $store.query).textFieldStyle(.plain).font(.system(size: 12))
            }
            .foregroundStyle(Theme.sub(scheme))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.hover(scheme)))
            .padding(.horizontal, 12).padding(.bottom, 8)

            if !store.allTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.allTags, id: \.self) { tag in
                            Button {
                                store.selectedTag = store.selectedTag == tag ? nil : tag
                            } label: {
                                Text("#\(tag)").font(.system(size: 11))
                                    .foregroundStyle(store.selectedTag == tag ? Theme.accent : Theme.sub(scheme))
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(Capsule().fill(
                                        store.selectedTag == tag ? Theme.selected(scheme) : Theme.hover(scheme)))
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 12)
                }.padding(.bottom, 8)
            }

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.filtered) { n in
                        NoteRow(note: n, selected: n.id == store.selectedID)
                            .onTapGesture { store.selectedID = n.id }
                            .contextMenu {
                                Button("ゴミ箱へ") { store.toggleTrash(n.id) }
                                Button("完全に削除", role: .destructive) { store.purge(n.id) }
                            }
                    }
                }.padding(.horizontal, 8).padding(.vertical, 6)
            }

            Rectangle().fill(Theme.border(scheme)).frame(height: 1)

            HStack(spacing: 12) {
                Button { store.showTrash.toggle() } label: {
                    Image(systemName: store.showTrash ? "trash.fill" : "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(store.showTrash ? Theme.accent : Theme.sub(scheme))
                }.buttonStyle(.plain)
                Text("\(store.notes.filter { !$0.isDeleted }.count)")
                    .font(.system(size: 11)).foregroundStyle(Theme.sub(scheme))
                Spacer()
                SyncButton().buttonStyle(.plain).font(.system(size: 12))
                ThemeToggle()
            }.padding(.horizontal, 16).padding(.vertical, 10)
        }
        .background(Theme.veil(scheme))
    }
}

struct NoteRow: View {
    let note: Note
    let selected: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(note.displayTitle).font(.system(size: 13, weight: .medium))
                .lineLimit(1).foregroundStyle(Theme.text(scheme))
            Text(note.excerpt.isEmpty ? " " : note.excerpt)
                .font(.system(size: 11)).lineLimit(1).foregroundStyle(Theme.sub(scheme))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(selected ? Theme.selected(scheme) : .clear))
        .contentShape(Rectangle())
    }
}

struct ThemeToggle: View {
    @AppStorage("appearance") private var appearance = "system"
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            switch appearance {
            case "system": appearance = "light"
            case "light": appearance = "dark"
            default: appearance = "system"
            }
        } label: {
            Image(systemName: appearance == "dark" ? "moon.fill"
                  : appearance == "light" ? "sun.max.fill" : "circle.lefthalf.filled")
                .font(.system(size: 12)).foregroundStyle(Theme.sub(scheme))
        }.buttonStyle(.plain).help("外観: \(appearance)")
    }
}

struct EditorView: View {
    @EnvironmentObject var store: NoteStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let note = store.selected {
                VStack(spacing: 0) {
                    TopBar(note: note)
                    Rectangle().fill(Theme.border(scheme)).frame(height: 1)
                    BodyPane(noteID: note.id)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text").font(.system(size: 28))
                    Text("ノートを選択、または ⌘N で新規作成").font(.system(size: 13))
                }.foregroundStyle(Theme.sub(scheme))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct TopBar: View {
    let note: Note
    @EnvironmentObject var store: NoteStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            Picker("", selection: $store.mode) {
                ForEach(EditorMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().frame(width: 230)

            Button {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.image]
                panel.allowsMultipleSelection = false
                if panel.runModal() == .OK, let url = panel.url,
                   let name = store.addImage(from: url) {
                    store.insertImage(noteID: note.id, imageName: name)
                }
            } label: {
                Image(systemName: "photo").font(.system(size: 13))
                    .foregroundStyle(Theme.sub(scheme))
            }.buttonStyle(.plain).help("画像を挿入")

            Spacer()

            Text("\(note.body.count) 文字").font(.system(size: 11))
                .foregroundStyle(Theme.sub(scheme))

            Menu {
                Button("タイトルをコピー") { store.copyTitle() }
                Button("本文をコピー") { store.copyBody() }
                Divider()
                Button("X用にコピー（280字に整形）") { store.copyForX() }
                Button("スレッド用にコピー（自動分割）") { store.copyThread() }
                Divider()
                Button("Markdownで書き出す…") { store.exportCurrent() }
                Button("すべてJSONで書き出す…") { store.exportAllJSON() }
                Button("JSONを読み込む…") { store.importJSON() }
            } label: {
                Image(systemName: "square.and.arrow.up").font(.system(size: 13))
                    .foregroundStyle(Theme.sub(scheme))
            }.menuStyle(.borderlessButton).frame(width: 26)
        }.padding(.horizontal, 18).padding(.vertical, 9)
    }
}

/// メモの画面の上に重ね、画像のドラッグだけを受ける。クリックと文字のドラッグは下の本文欄などへ通す（DECISIONS.md D12）
private struct ImageDropCatcher: NSViewRepresentable {
    let perform: ([NSItemProvider]) -> Bool
    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.perform = perform }

    final class Catcher: NSView {
        var perform: ([NSItemProvider]) -> Bool = { _ in false }
        private var operation: NSDragOperation = []

        override init(frame: NSRect) {
            super.init(frame: frame)
            registerForDraggedTypes([.fileURL, .png, .tiff])
        }
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
            let board = info.draggingPasteboard
            operation = board.types?.contains(.fileURL) == true && imageFiles(board).isEmpty ? [] : .copy
            return operation
        }
        override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { operation }
        override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
            let board = info.draggingPasteboard
            if board.types?.contains(.fileURL) == true {
                return perform(imageFiles(board).map { NSItemProvider(object: $0) })
            }
            // TIFF は Web 版で表示できないブラウザがあるので、劣化のない PNG にして入れる
            guard let png = board.data(forType: .png) ?? board.data(forType: .tiff)
                .flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) else { return false }
            return perform([NSItemProvider(item: png as NSData, typeIdentifier: UTType.png.identifier)])
        }

        private func imageFiles(_ board: NSPasteboard) -> [NSURL] {
            board.readObjects(forClasses: [NSURL.self], options: [
                .urlReadingFileURLsOnly: true,
                .urlReadingContentsConformToTypes: [UTType.image.identifier]
            ]) as? [NSURL] ?? []
        }
    }
}

private final class DroppedImages { var byOrder: [Int: String] = [:] }

struct BodyPane: View {
    let noteID: UUID
    @EnvironmentObject var store: NoteStore
    @Environment(\.colorScheme) private var scheme

    private var titleBinding: Binding<String> {
        Binding(get: { store.notes.first(where: { $0.id == noteID })?.title ?? "" },
                set: { store.update(id: noteID, title: $0) })
    }
    private var bodyBinding: Binding<String> {
        Binding(get: { store.notes.first(where: { $0.id == noteID })?.body ?? "" },
                set: { store.update(id: noteID, body: $0) })
    }
    private var bodyText: String {
        store.notes.first(where: { $0.id == noteID })?.body ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("無題のノート", text: titleBinding)
                .textFieldStyle(.plain).font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.text(scheme))
                .padding(.horizontal, 42).padding(.top, 30).padding(.bottom, 8)

            TagEditor(noteID: noteID)
            content
        }
        .onDrop(of: [.fileURL, .image], isTargeted: nil, perform: drop)
        .overlay(ImageDropCatcher(perform: drop))
    }

    /// 画像を、ドロップした順に、ドロップした時点のメモへ入れる
    private func drop(_ providers: [NSItemProvider]) -> Bool {
        let id = noteID, store = store, names = DroppedImages(), group = DispatchGroup()
        for (i, p) in providers.enumerated() {
            // 受け取ったファイルは、このクロージャを抜けると消えることがあるので、ここで写す
            let take: (URL?) -> Void = { url in
                let name = url.flatMap { Self.isImage($0) ? store.addImage(from: $0) : nil }
                DispatchQueue.main.async { names.byOrder[i] = name; group.leave() }
            }
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { url, _ in take(url.map { ($0 as NSURL).filePathURL ?? $0 }) }
            } else if let type = [UTType.png, .jpeg, .gif, .webP, .image]
                .first(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) {
                group.enter()
                _ = p.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in take(url) }
            }
        }
        group.notify(queue: .main) {
            for i in providers.indices {
                if let name = names.byOrder[i] { store.insertImage(noteID: id, imageName: name) }
            }
        }
        return true
    }

    private static func isImage(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .image) == true
    }

    @ViewBuilder private var content: some View {
        switch store.mode {
        case .edit: editor
        case .preview: preview
        case .split: HSplitView { editor; preview }
        }
    }

    private var preview: some View {
        MarkdownView(text: bodyText, imagesURL: store.imagesURL, imagesRevision: store.imagesRevision) {
            store.resizeImage(noteID: noteID, line: $0, original: $1, size: $2)
        }
    }

    private var editor: some View {
        TextEditor(text: bodyBinding)
            .font(.system(size: 15)).foregroundStyle(Theme.text(scheme))
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 34)
    }
}

struct TagEditor: View {
    let noteID: UUID
    @EnvironmentObject var store: NoteStore
    @Environment(\.colorScheme) private var scheme
    @State private var newTag = ""

    var body: some View {
        let tags = store.notes.first(where: { $0.id == noteID })?.tags ?? []
        HStack(spacing: 6) {
            ForEach(tags, id: \.self) { t in
                HStack(spacing: 4) {
                    Text(t).font(.system(size: 11))
                    Button { store.removeTag(t, from: noteID) } label: {
                        Image(systemName: "xmark").font(.system(size: 8))
                    }.buttonStyle(.plain)
                }
                .foregroundStyle(Theme.sub(scheme))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(Theme.hover(scheme)))
            }
            TextField("タグを追加", text: $newTag)
                .textFieldStyle(.plain).font(.system(size: 11)).frame(width: 90)
                .onSubmit { store.addTag(newTag, to: noteID); newTag = "" }
        }.padding(.horizontal, 42).padding(.bottom, 10)
    }
}
