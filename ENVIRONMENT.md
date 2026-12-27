# ENVIRONMENT — Codespaces / Actions / パスワードレス

## 全体像

| 役割 | 実体 | 認証 | 覚えること |
|---|---|---|---|
| 開発環境（ブラウザIDE） | GitHub Codespaces | GitHubセッション継承 | なし |
| ビルド実行 | GitHub Actions (macos-15-intel) | `GITHUB_TOKEN` 自動発行 | なし |
| 公開 | GitHub Pages / Releases | 同上 | なし |
| 端末インストール | AltStore（端末側署名） | なし | なし |

**保存されたパスワードは0個。** 忘れる余地がない設計。

## Codespaces

`.devcontainer/devcontainer.json` により：
- VS Code（ブラウザ版）が起動
- 起動時に `python3 -m http.server 8080 -d PWA` が自動で走る
- ポート8080が自動でブラウザタブに開く（PWAプレビュー）

起動: リポジトリ → `Code` → `Codespaces` → `Create codespace on main`

**注意**: Codespaces は Linux。Swift/SwiftUI のビルドはできない。ビルドは Actions に任せる。

## Actions

`.github/workflows/build.yml` のジョブ：

| ジョブ | ランナー | やること |
|---|---|---|
| `mac` | macos-15-intel | XcodeGen → xcodebuild → zip → artifact |
| `ios` | macos-15-intel | XcodeGen → xcodebuild → Payload → ipa → artifact |
| `release` | ubuntu | アイコン生成 → AltStoreソース生成 → Pages artifact → Release作成 |
| `pages` | ubuntu | Pages デプロイ |

`permissions` で `contents: write` / `pages: write` / `id-token: write` を付与。
`GITHUB_TOKEN` はジョブ終了時に自動失効。

## Pages の有効化

`actions/configure-pages@v5` に `enablement: true` を渡しているので、
**Settings → Pages を手で触る必要はない**（初回のみ権限エラーが出たら手動で Source: GitHub Actions に設定）。

## もし PAT を使いたい場合（非推奨）

Fine-grained token を作る：
- Repository access: `koikoi` のみ
- Permissions: `Contents: Read and write`, `Pages: Read and write`
- Expiration: 7 days
- 使い終わったら即 Revoke

ただし **CI は GITHUB_TOKEN で足りる**ので、通常は不要。

## 無料枠の目安

- Codespaces: 月60時間（Free）
- Actions: Public リポジトリは無料（macOS は消費係数10倍だが Public なら課金なし）
- Pages: 1GB / 月100GB転送
