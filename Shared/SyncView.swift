import SwiftUI

struct SyncButton: View {
    @EnvironmentObject var sync: SyncManager
    @Environment(\.colorScheme) private var scheme
    @State private var show = false

    var body: some View {
        Button { show = true } label: {
            Image(systemName: icon).foregroundStyle(color)
        }
        .accessibilityLabel("同期: \(sync.statusText)")
        .help("同期: \(sync.statusText)")
        .sheet(isPresented: $show) { SyncView() }
    }

    private var icon: String {
        if case .error = sync.status { return "exclamationmark.icloud" }
        return sync.repo == nil ? "icloud.slash" : "arrow.triangle.2.circlepath"
    }
    private var color: Color {
        if case .ok = sync.status { return Theme.accent }
        return Theme.sub(scheme)
    }
}

struct SyncView: View {
    @EnvironmentObject var sync: SyncManager
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var repo = ""
    @State private var token = ""
    @State private var pass = ""
    @State private var message = ""
    @State private var connecting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("同期").font(.headline).foregroundStyle(Theme.text(scheme))
            if let name = sync.repo {
                Text(sync.statusText).font(.callout).foregroundStyle(Theme.text(scheme))
                Text(name).font(.caption).foregroundStyle(Theme.sub(scheme))
                Button("今すぐ同期") { sync.run() }.buttonStyle(.borderedProminent).disabled(sync.status == .busy)
                Button("この端末の同期をオフ") { sync.disconnect() }
            } else {
                Text("あなたの GitHub の非公開リポジトリに、この端末で暗号化してから保存します。どの端末でも同じ3つを入力してください。")
                    .font(.callout).foregroundStyle(Theme.text(scheme))
                field("リポジトリ") { TextField("名前/koikoi-data", text: $repo) }
                field("アクセスキー") { SecureField("github_pat_…", text: $token) }
                field("合言葉（10文字以上）") { SecureField("", text: $pass) }
                Text("合言葉は GitHub にも送られず、忘れると保存先のデータは読めません。端末内のメモは残ります。")
                    .font(.caption).foregroundStyle(Theme.sub(scheme))
                if !message.isEmpty { Text(message).font(.callout).foregroundStyle(Theme.accent) }
                Button(connecting ? "接続しています…" : "同期を始める") { connect() }
                    .buttonStyle(.borderedProminent)
                    .disabled(connecting || repo.isEmpty || token.isEmpty || pass.isEmpty)
            }
            Spacer(minLength: 0)
            Button("閉じる") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 400)
        #else
        .frame(maxWidth: .infinity, alignment: .leading)
        #endif
        .background(Theme.bg(scheme))
    }

    private func field<F: View>(_ label: String, @ViewBuilder _ input: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(Theme.sub(scheme))
            input().textFieldStyle(.roundedBorder).autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
        }
    }

    private func connect() {
        connecting = true; message = ""
        Task {
            do {
                try await sync.connect(repo: repo, token: token, passphrase: pass)
                token = ""; pass = ""
            } catch let e as SyncError {
                message = e.code == .conflict ? "もう一度お試しください" : e.message
            } catch { message = "設定に失敗しました" }
            connecting = false
        }
    }
}
