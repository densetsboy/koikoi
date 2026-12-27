# koikoi — オフライン下書きアプリ

自分専用のブログ下書きアプリ。Mac / iPhone(PWA) / iPhone(ネイティブ) の3種。
書いた内容は端末内に保存し（任意で、暗号化して自分の GitHub 非公開リポジトリ経由で同期。`SYNC.md`）、X / note へは「コピー＆ペースト」で公開する。

## 3行サマリ
- **完了**：3アプリのコード、CI/CD、Codespaces環境、改名(BlackNote→koikoi)
- **未完了**：実機での動作確認、初回デプロイ、アイコン差し替え（任意）
- **次にやる**：GitHubへpush → Actions緑化 → 4本のURLで動作確認

## 読む順番
1. `HANDOFF.md` … 現状と設計の全体像（**必読**）
2. `TASKS.md` … 何が終わっていて何が残っているか
3. `ENVIRONMENT.md` … Codespaces / Actions の使い方
4. `DECISIONS.md` … なぜこの設計なのか
5. `TROUBLESHOOTING.md` … 詰まったとき
6. `MANIFEST.md` … ファイル一覧

## クイックスタート
```bash
gh repo create koikoi --public
git init && git add . && git commit -m "init"
git remote add origin https://github.com/<user>/koikoi.git
git push -u origin main
```
→ Actions が自動でビルド → Releases と Pages に公開される。

## 公開URL（`<user>` を置換）
- PWA:      `https://<user>.github.io/koikoi/`
- Mac:      `https://github.com/<user>/koikoi/releases/latest/download/koikoi-mac.zip`
- iPhone:   `https://github.com/<user>/koikoi/releases/latest/download/koikoi.ipa`
- AltStore: `https://<user>.github.io/koikoi/altstore-source.json`
