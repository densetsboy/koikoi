import SwiftUI
import PhotosUI

struct iOSContentView: View {
    @EnvironmentObject var store: NoteStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.filtered) { n in
                    NavigationLink { iOSEditorView(noteID: n.id) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(n.displayTitle).font(.headline)
                            if !n.excerpt.isEmpty {
                                Text(n.excerpt).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { store.toggleTrash(n.id) } label: {
                            Label("ゴミ箱", systemImage: "trash")
                        }
                    }
                }
                .listRowBackground(Theme.veil(scheme))
            }
            .scrollContentBackground(.hidden)
            .background(KoikoiPond())
            .navigationTitle("koikoi")
            .searchable(text: $store.query, prompt: "検索")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { store.showTrash.toggle() } label: {
                        Image(systemName: store.showTrash ? "trash.fill" : "trash")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { SyncButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { store.createNote() } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
        }
    }
}

struct iOSEditorView: View {
    let noteID: UUID
    @EnvironmentObject var store: NoteStore
    @Environment(\.dismiss) private var dismiss
    @State private var photoItem: PhotosPickerItem?
    @State private var showShare = false
    @State private var shareText = ""
    @State private var showPreview = false

    var body: some View {
        let note = store.notes.first(where: { $0.id == noteID })
        VStack(spacing: 0) {
            if let n = note {
                TextField("無題のノート", text: Binding(
                    get: { n.title },
                    set: { store.update(id: noteID, title: $0) }
                )).font(.largeTitle.bold()).padding()

                TagBar(noteID: noteID).padding(.horizontal)

                if showPreview {
                    MarkdownView(text: n.body, imagesURL: store.imagesURL, imagesRevision: store.imagesRevision) {
                        store.resizeImage(noteID: noteID, line: $0, original: $1, size: $2)
                    }
                } else {
                    TextEditor(text: Binding(
                        get: { n.body },
                        set: { store.update(id: noteID, body: $0) }
                    )).font(.body).scrollContentBackground(.hidden).padding(.horizontal)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KoikoiPond())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showPreview.toggle() } label: {
                    Image(systemName: showPreview ? "pencil" : "eye")
                }.accessibilityLabel(showPreview ? "編集" : "プレビュー")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("タイトルをコピー") { if let n = note { UIPasteboard.general.string = n.displayTitle } }
                    Button("本文をコピー") { if let n = note { UIPasteboard.general.string = n.body } }
                    Button("X用にコピー") { if let n = note { UIPasteboard.general.string = NoteStore.forX(n) } }
                    Button("スレッド用にコピー") {
                        if let n = note {
                            UIPasteboard.general.string = NoteStore.threadParts(n).joined(separator: "\n\n---\n\n")
                        }
                    }
                    Divider()
                    Button("共有…") { if let n = note { shareText = n.body; showShare = true } }
                    Divider()
                    Button("ゴミ箱へ", role: .destructive) { store.toggleTrash(noteID); dismiss() }
                } label: { Image(systemName: "ellipsis.circle") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo")
                }
            }
        }
        .onChange(of: photoItem) { item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self),
                   let name = store.addImage(data: data) {
                    store.insertImage(noteID: noteID, imageName: name)
                }
                photoItem = nil
            }
        }
        .sheet(isPresented: $showShare) { ShareSheet(items: [shareText]) }
    }
}

struct TagBar: View {
    let noteID: UUID
    @EnvironmentObject var store: NoteStore
    @State private var newTag = ""

    var body: some View {
        let tags = store.notes.first(where: { $0.id == noteID })?.tags ?? []
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { t in
                    HStack(spacing: 4) {
                        Text(t).font(.caption2)
                        Button { store.removeTag(t, from: noteID) } label: {
                            Image(systemName: "xmark").font(.system(size: 8))
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Color(.secondarySystemBackground)))
                }
                TextField("＋タグ", text: $newTag).font(.caption2).frame(width: 70)
                    .onSubmit { store.addTag(newTag, to: noteID); newTag = "" }
            }
        }
    }
}
