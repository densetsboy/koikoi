# TROUBLESHOOTING

## Actions

| 症状 | 原因 | 対処 |
|---|---|---|
| `xcodegen: command not found` | XcodeGen 未導入 | workflow の `Install XcodeGen` が成功しているか確認（Intel ランナーの brew は遅いため公式バイナリを使用） |
| `xcodebuild: error: scheme not found` | project.yml のターゲット名と不一致 | `KoikoiMac` / `KoikoiOS` を確認 |
| `koikoi.app` が見つからない | `PRODUCT_NAME` 未設定 | `project.yml` に `PRODUCT_NAME: koikoi` |
| `Pages not enabled` | configure-pages の enablement | `enablement: true` を確認。だめなら Settings→Pages を手動で GitHub Actions に |
| Release が作られない | permissions 不足 | `contents: write` を確認 |
| `softprops/action-gh-release` が 422 | 同名タグが既にある | タグを `v1.0.1` に上げる、または既存Releaseを削除 |
| ipa が 0 バイト | Payload のパス誤り | `build/Build/Products/Release-iphoneos/koikoi.app` を確認 |

## Mac アプリ

| 症状 | 原因 | 対処 |
|---|---|---|
| 「開発元を確認できません」 | ad-hoc署名 | **右クリック → 開く**（初回のみ） |
| 起動しても何も出ない | サンドボックス権限 | `koikoi.entitlements` の `files.user-selected.read-write` を確認 |
| 画像が挿入できない | NSOpenPanel の権限 | 同上 |
| 保存されない | Application Support のパス誤り | `~/Library/Application Support/koikoi/posts/` を確認 |

## iOS ネイティブ

| 症状 | 原因 | 対処 |
|---|---|---|
| AltStore でインストール失敗 | ipa構造 | `Payload/koikoi.app` の階層か確認。`zip -r` に切替 |
| 7日で起動しなくなる | 無料署名の期限 | AltStore で Refresh |
| 画像が選べない | Info.plist の権限 | `NSPhotoLibraryUsageDescription` を追加（project.ymlに追加済み） |

## PWA

| 症状 | 原因 | 対処 |
|---|---|---|
| オフラインで動かない | `file://` で開いた | `https://` か `localhost` で開く（SWの制約） |
| ホーム画面追加で standalone にならない | manifest 未読込 | DevTools → Application → Manifest を確認 |
| データが消えた | ブラウザのサイトデータ削除 | 仕様。JSON export で運用回避 |
| `prompt()` が反応しない | iOS standalone の制約 | T11 で独自モーダルに置換 |
| 画像が出ない | IndexedDB 未保存 | DevTools → Application → IndexedDB を確認 |
| 古いUIが出る | SWキャッシュ | `CACHE` 名を `koikoi-v4` のように上げる |

## データ

| 症状 | 原因 | 対処 |
|---|---|---|
| 旧 BlackNote のデータが消えた | 移行失敗 | `~/Library/Application Support/BlackNote/` が残っているか確認。手動で `koikoi/` にリネーム |
| JSON import で重複 | マージ規則 | `updated` の新しい方のみ採用（仕様） |
| 画像が import されない | Base64 復号失敗 | `exportAll` の `btoa` チャンク処理を確認 |
