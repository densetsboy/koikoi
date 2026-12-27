# SYNC — 同期のしくみ

Mac / iPhone / Web(PWA) のメモを、本人の GitHub の**非公開リポジトリ**に、端末側で**暗号化してから**預ける。
オフラインでも全機能が動き、つながったときに自動で同期する。初期状態はオフ。

## 使い始める

1. GitHub で非公開リポジトリを作る（例: `koikoi-data`。中身は空でよい。アプリのソースがある `koikoi` は公開なので使わない）
2. GitHub の Settings → Developer settings → Personal access tokens → **Fine-grained tokens** でアクセスキーを作る
   - Repository access: **Only select repositories** → `koikoi-data` だけ
   - Permissions → Repository permissions → **Contents: Read and write**（ほかは付けない）
   - 有効期限は自由。切れたら作り直し、各端末で同期をオフ → 同じ合言葉で設定し直す（続きから再開する）
3. 各端末の同期ボタンから、リポジトリ名・アクセスキー・合言葉（10文字以上）を入れる。合言葉は全端末で同じものにする

合言葉を忘れると保存先のデータは読めない（端末内のメモは無事）。その場合は新しい空のリポジトリで設定し直す。
端末をなくしたら、GitHub でそのアクセスキーを削除する。

## いつ同期するか

起動時・画面に戻ったとき・オンラインに戻ったとき・入力が止まって15秒後・表示中は60秒ごと。

## 規則

- 片方だけ変わった → 変わった側を採用
- 両方変わった → `updated` が新しい側を採用。負けた側は「（競合コピー）」という別ノートで残す
- ゴミ箱は普通の変更として伝わる。Mac の「完全に削除」は `purged/` の印で伝わる
- 印が無い限り、どちらの側の欠落も削除とは見なさない（端末や保存先のデータが消えても、もう一方を消さない）
- 完全に削除した直前に別の端末で編集されていたら、編集を残す
- 画像は本文から参照されているものだけ送る。自動では削除しない

## 保存先の形

```
koikoi.json              形式の版・塩・反復回数・合言葉の確認用データ（秘密ではない）
posts/<UUID>.md.enc      Markdown + frontmatter を暗号化したもの
images/<名前>.enc        画像
purged/<UUID>.enc        完全に削除した印
```

- 鍵: PBKDF2-SHA256（60万回、合言葉は NFKC 正規化）→ AES-256-GCM
- ファイル: `iv(12) + 暗号文 + tag(16)`。パスを認証データに含め、ファイルの入れ替えを検出する
- GitHub から見えるもの: ノートと画像の件数・大きさ・更新時刻。題名と本文は見えない
- リポジトリが公開になっていたら、同期を止める
- 変更の履歴（暗号化済み）は GitHub に残る。完全に削除しても過去の履歴からは消えない。消すにはリポジトリごと削除する

## 端末側の置き場所

| | アクセスキーと鍵 | 同期の状態 |
|---|---|---|
| Mac / iPhone アプリ | キーチェーン | `koikoi/sync-state.json` |
| Web | IndexedDB `koikoi-sync`（鍵は取り出し不可の CryptoKey） | 同左 |

合言葉そのものは保存しない。Mac 版は ad-hoc 署名なので、アプリを更新するとキーチェーンの使用許可を聞かれることがある。

## コード

`PWA/sync.js` と `Shared/SyncEngine.swift` は同じ規則の2つの実装。**必ず両方を直す**。
`tests/vectors.json` が互換性の見本で、両方のテストが読む。

```bash
node --test tests/sync.test.js
swiftc -parse-as-library Shared/Note.swift Shared/NoteStore.swift Shared/SyncEngine.swift tests/SyncTests.swift -o /tmp/t && /tmp/t tests/vectors.json
```
