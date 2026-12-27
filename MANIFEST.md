# MANIFEST — ファイル一覧

## ドキュメント

| ファイル | 役割 | 読むべき人 |
|---|---|---|
| README.md | 入口・クイックスタート | 全員 |
| HANDOFF.md | 現状・設計・制約・優先順 | **必読** |
| CLAUDE.md | Claude への指示 | Claude |
| TASKS.md | タスクと受け入れ条件 | 全員 |
| ENVIRONMENT.md | Codespaces/Actions | 環境構築する人 |
| DECISIONS.md | 設計判断の理由 | 変更を入れる人 |
| SYNC.md | 同期の使い方・規則・ファイル形式 | 使う人・同期を触る人 |
| TROUBLESHOOTING.md | 症状別対処 | 詰まった人 |
| MANIFEST.md | これ | 全員 |
| STATE.json | 機械可読な状態 | ツール |

## ソースコード

| パス | 行数目安 | 役割 | 変更頻度 |
|---|---|---|---|
| `project.yml` | 45 | XcodeGen定義。真実の源 | 低 |
| `.devcontainer/devcontainer.json` | 25 | Codespaces設定 | 低 |
| `.github/workflows/build.yml` | 130 | CI/CD | 中 |
| `Shared/Note.swift` | 50 | データモデル | **低（互換性）** |
| `Shared/Theme.swift` | 25 | 配色。ダークモード | 低 |
| `Shared/NoteStore.swift` | 400 | 状態管理・永続化・公開処理 | 中 |
| `Shared/MarkdownView.swift` | 150 | Markdownレンダラ（Swift） | 中 |
| `Shared/SyncEngine.swift` | 480 | 同期エンジン・暗号化・GitHub（Swift） | **低（互換性）** |
| `Shared/SyncManager.swift` | 230 | 同期の時機・キーチェーン | 低 |
| `Shared/SyncView.swift` | 120 | 同期の設定画面 | 低 |
| `Mac/KoikoiApp.swift` | 30 | Macエントリ・メニュー | 低 |
| `Mac/MacContentView.swift` | 330 | Mac UI全部 | 高 |
| `Mac/koikoi.entitlements` | 8 | サンドボックス | 低 |
| `iOS/KoikoiApp.swift` | 12 | iOSエントリ | 低 |
| `iOS/iOSContentView.swift` | 170 | iOS UI | 高 |
| `iOS/Platform.swift` | 12 | ShareSheet | 低 |
| `PWA/index.html` | 80 | マークアップ | 中 |
| `PWA/styles.css` | 200 | スタイル・ダークモード | 高 |
| `PWA/app.js` | 450 | PWA全ロジック | 高 |
| `PWA/sync.js` | 400 | 同期エンジン・暗号化・GitHub（JS） | **低（互換性）** |
| `PWA/sync-ui.js` | 140 | 同期の時機・設定画面 | 低 |
| `tests/` | - | 同期と画像表示のテスト（JS / Swift）と互換見本 | 低 |
| `PWA/sw.js` | 35 | Service Worker | 低 |
| `PWA/sw-register.js` | 3 | Service Worker の登録 | 低 |
| `PWA/manifest.webmanifest` | 20 | PWAメタ | 低 |
| `PWA/koi.js` | 220 | 背景を泳ぐ、文字でできた錦鯉 | 低 |
| `Shared/KoikoiPond.swift` | 240 | 同上（Mac / iOS。`koi.js` と同じ計算） | 低 |
| `tools/icon.svg` | 1 | アイコンの元の絵 | 低 |
| `tools/make-icons.js` | 45 | `icon.svg` から全サイズの PNG を書き出す（要 Playwright） | 低 |

## 依存関係

```
Note.swift ← NoteStore.swift ← MacContentView.swift
                            ← iOSContentView.swift
Theme.swift ← MacContentView.swift / MarkdownView.swift
MarkdownView.swift ← MacContentView.swift
project.yml → build.yml（scheme名が一致必須）
```

## 生成物（gitignore推奨）

```
koikoi.xcodeproj/
build/
Payload/
*.ipa
*.zip
PWA/altstore-source.json  ← CIが生成
```
