# CLAUDE.md — koikoi

Claude は作業前に必ず `HANDOFF.md` と `TASKS.md` も参照すること。

## プロジェクト

オフライン下書きアプリ「koikoi」。Mac(SwiftUI) / iPhone PWA(素のJS) / iPhone(SwiftUI) の3クライアント。
サーバーなし、外部APIなし、DBなし。保存形式は Markdown + frontmatter。

## ディレクトリ

```
Shared/   3クライアント共通のSwift（Note, Theme, NoteStore, MarkdownView）
Mac/      macOS専用SwiftUI
iOS/      iOS専用SwiftUI
PWA/      素のHTML/CSS/JS。ビルド不要
project.yml          XcodeGenの定義（.xcodeprojは生成物・gitignore）
.github/workflows/   CI/CD
.devcontainer/       Codespaces設定
```

## よく使うコマンド

```bash
# Xcodeプロジェクト生成（必須。.xcodeprojはコミットしない）
brew install xcodegen && xcodegen generate

# Mac ビルド
xcodebuild -project koikoi.xcodeproj -scheme KoikoiMac -configuration Debug build

# iOS ビルド（署名なし）
xcodebuild -project koikoi.xcodeproj -scheme KoikoiOS -sdk iphoneos CODE_SIGNING_ALLOWED=NO build

# PWA ローカルプレビュー（SWはhttps/localhostのみ）
python3 -m http.server 8080 -d PWA

# CI 手動実行
gh workflow run build.yml
gh run watch
```

## コーディング規約

- **Swift**: SwiftUI のみ。UIKitは `ShareSheet` / `PhotosPicker` のラップのみ許可。
- **Swift**: `NoteStore` が唯一の状態源。Viewに状態を持たせない（`@State` はUIローカルのみ）。
- **JS**: フレームワーク禁止。素のDOM API。ビルドツール禁止。
- **JS**: `innerHTML` にユーザー入力を入れるときは必ず `esc()` を通す。
- **命名**: アプリ名は `koikoi`（小文字）。Swiftの型名は `Koikoi*`。
- **色**: 直接 `Color.white` 等を書かず `Theme.*(scheme)` を使う。ダークモード対応が壊れるため。
- **保存**: `NoteStore` の `scheduleSave()` 経由。直接ファイル書き込みしない。

## 触ってはいけないもの

- `Shared/NoteStore.swift` の `encode` / `decode` … 保存形式の互換性。変えるならマイグレーション必須。
- `PWA/app.js` の `KEY = 'koikoi.notes.v1'` … 変えると既存ユーザーデータが消える。
- `project.yml` の `PRODUCT_NAME: koikoi` … Actions のパスと直結。
- `.github/workflows/build.yml` の scheme 名 `KoikoiMac` / `KoikoiOS`。

## 完了定義（DoD）

1. `xcodegen generate` がエラーなし
2. `xcodebuild` で Mac / iOS 両方がビルド成功
3. PWA が `python3 -m http.server` で起動し、コンソールエラー0
4. 変更したら `TASKS.md` を更新
5. 破壊的変更は `DECISIONS.md` に追記

## 現在の最優先タスク

`TASKS.md` の **P0** を上から順に。新機能追加より「動かして緑にする」が先。
