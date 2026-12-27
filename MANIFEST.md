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
| `Mac/KoikoiApp.swift` | 30 | Macエントリ・メニュー | 低 |
| `Mac/MacContentView.swift` | 330 | Mac UI全部 | 高 |
| `Mac/koikoi.entitlements` | 8 | サンドボックス | 低 |
| `iOS/KoikoiApp.swift` | 12 | iOSエントリ | 低 |
| `iOS/iOSContentView.swift` | 170 | iOS UI | 高 |
| `iOS/Platform.swift` | 12 | ShareSheet | 低 |
| `PWA/index.html` | 80 | マークアップ | 中 |
| `PWA/styles.css` | 200 | スタイル・ダークモード | 高 |
| `PWA/app.js` | 450 | PWA全ロジック | 高 |
| `PWA/sw.js` | 35 | Service Worker | 低 |
| `PWA/sw-register.js` | 3 | Service Worker の登録 | 低 |
| `PWA/manifest.webmanifest` | 20 | PWAメタ | 低 |
| `PWA/koi.js` | 150 | 背景を泳ぐ鯉の影 | 低 |
| `Shared/KoikoiPond.swift` | 165 | 同上（Mac / iOS。`koi.js` と同じ計算） | 低 |
| `tools/make-icons.py` | 180 | 鯉のドット絵アイコンを全サイズ書き出す | 低 |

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
