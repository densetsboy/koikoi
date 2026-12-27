# DECISIONS — 設計判断

## D01: PWA を選んだ（Capacitor / React Native ではなく）

**文脈**: 「App Store を通さず、ブラウザから iPhone に入れたい」
**決定**: 素の HTML/CSS/JS + Service Worker + manifest
**理由**: App Store審査なし・インストール手順が「ホーム画面に追加」だけ・ビルド不要で保守が軽い
**却下**: Capacitor（ビルド工程が増える）、React Native（Expo Goは結局ストア）
**影響**: ローカルFSに書けない → 画像は IndexedDB。`prompt()` など一部APIに制約

## D02: サーバーを持たない

**文脈**: 個人用。同期したいのは自分だけ
**決定**: 同期は JSON export/import の手動往復
**理由**: 認証・DB・運用コストが全部ゼロになる。壊れない
**却下**: Firebase（無料枠管理が面倒）、自前API（運用が増える）
**影響**: リアルタイム同期はない。画像はBase64でJSONに同梱（ファイルサイズ増）

## D03: 外部APIを呼ばない（X/note自動投稿なし）

**文脈**: X と note に公開したい
**決定**: 「コピー」ボタンのみ。OAuthもトークン管理もしない
**理由**: トークン失効・レート制限・API仕様変更の運用から解放される。貼るだけなら絶対壊れない
**却下**: X API v2 連携（無料枠が狭い、仕様変更が多い）
**影響**: 手動ペーストの手間。ただし下書き用途なら許容

## D04: 保存形式を Markdown + frontmatter にした

**文脈**: 3クライアントで同じデータを扱う
**決定**: `posts/<uuid>.md` + YAML風frontmatter
**理由**: 人が読める・git管理できる・将来Obsidian等と相互運用可能
**却下**: SQLite（PWAで扱いにくい）、JSON単一ファイル（手で編集しづらい）
**影響**: パース処理を3箇所に書く必要がある（Swift / JS）

## D05: 画像の参照形式をクライアントで分けた

**文脈**: PWAはローカルFSに書けない
**決定**: Mac/iOS は `images/xxx.png`、PWA は `img_xxxx`（IndexedDBキー）
**理由**: 同一Markdown内で判別可能にするため接頭辞で分岐
**影響**: 相互運用時にパス変換が必要（未実装。T14で対応）

## D06: アプリ名を koikoi にした

**文脈**: 途中まで BlackNote で作っていた
**決定**: koikoi に改名。旧データは初回起動時に自動移行
**理由**: ユーザー指定
**影響**: 保存フォルダ・localStorageキー・IndexedDB名・bundle id・成果物名すべて変更。
移行コードを `NoteStore.init` と `app.js` 冒頭に入れた

## D07: XCodeGen を採用

**文脈**: `.xcodeproj` はコンフリクトしやすい
**決定**: `project.yml` を真実とし、`.xcodeproj` は生成物（gitignore）
**理由**: 差分が読める、CIで再現可能
**影響**: 初回に `brew install xcodegen` が必要

## D08: ad-hoc 署名で配布

**文脈**: Apple Developer Program ($99/年) を避けたい
**決定**: `CODE_SIGN_IDENTITY="-"` でad-hoc署名、iPhoneは未署名ipa + AltStore
**理由**: 無料で配布可能
**影響**: Macは初回「右クリック→開く」。iPhoneは7日ごと再署名

## D09: decode で frontmatter 直後の空行を1つ取り除く

**文脈**: `encode` が入れる空行を `decode` が本文に含めていたため、読み書きのたびに先頭の改行が増えていた
**決定**: `decode` で先頭の改行を1つだけ取り除く（2026-12-27 本人了承）
**理由**: `encode` と保存形式を変えずに、往復で本文が一致する
**影響**: マイグレーション不要。すでに増えた改行は自動では消えない

## D10: PWA の通信先を CSP で制限し、外部画像を表示しない

**文脈**: メモの内容が端末の外へ出ないことを、コードの注意だけでなくブラウザ側でも保証したい
**決定**: `index.html` の CSP で通信先を自サイトだけにする。外部サーバーの画像は読み込まず、リンクとして表示する
**理由**: 外部画像は、メモを開いただけで相手に IP アドレスと時刻が伝わる
**影響**: `index.html` に inline script を書けない。外部へ接続する機能を足すときは `connect-src` にその接続先だけを追加する
