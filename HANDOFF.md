# HANDOFF — koikoi

最終更新: 2025-01-15 / 版: v1.0.0-dev

---

## 1. これは何か

**koikoi** は、個人が blog / X / note 用の下書きを**オフラインで書くためだけ**のアプリ。
公開機能は持たず、「コピーして貼る」だけ。サーバーもアカウントもDBも無い。

3つのクライアントが同じ Markdown + frontmatter 形式を読み書きする。

| クライアント | 実体 | 配布 |
|---|---|---|
| Mac | SwiftUI ネイティブ | GitHub Releases の zip |
| iPhone (PWA) | 静的Web + Service Worker | GitHub Pages |
| iPhone (ネイティブ) | SwiftUI | GitHub Releases の未署名 ipa（AltStore） |

---

## 2. 現状サマリ

### 完了している
- [x] 3クライアントのソースコード全文
- [x] データモデル（Note / frontmatter / JSON export）
- [x] 機能: 作成・編集・検索・タグ・ゴミ箱・自動保存・Markdownプレビュー
- [x] 機能: 画像添付（Mac=ファイル / PWA=IndexedDB / iOS=PhotosPicker）
- [x] 機能: X用280字整形コピー / スレッド自動分割コピー(1/N)
- [x] 機能: JSON書き出し・読み込み（画像をBase64で同梱）
- [x] ライト/ダーク/システム追従
- [x] 改名 BlackNote → koikoi（旧データ自動移行つき）
- [x] GitHub Actions ワークフロー（Mac/iOSビルド・Pages・Release・AltStoreソース自動生成）
- [x] devcontainer（Codespaces でブラウザIDE + PWA自動プレビュー）
- [x] パスワードレス設計（GITHUB_TOKEN のみ）

### 未完了 / 未検証
- [ ] 実機・実ブラウザでの動作確認（**コードは書けたが一度も実行していない**）
- [ ] 初回 GitHub push と Actions の緑化
- [x] PWA アイコンPNGのリポジトリ投入（`python3 tools/make-icons.py` で再生成できる）
- [ ] Mac アプリの Gatekeeper 挙動確認（ad-hoc署名）
- [ ] AltStore での実インストール確認
- [ ] iPhone での日本語IME・キーボード回避のUX確認

> **最重要**：このプロジェクトは**設計とコードは完成しているが、実行検証がゼロ**。
> 引き継ぎ後の最優先タスクは「動かして、出たエラーを潰す」こと。新機能追加ではない。

---

## 3. アーキテクチャ

### 3.1 データモデル（唯一の真実）

```swift
struct Note {
    id: UUID
    title: String
    body: String        // Markdown
    tags: [String]
    created: Date
    updated: Date
    deleted: Bool       // 論理削除
}
```

### 3.2 永続化フォーマット（3クライアント共通）

Mac / iOS ネイティブは `posts/<uuid>.md` として保存：

```markdown
---
id: 550E8400-E29B-41D4-A716-446655440000
title: 記事タイトル
tags: メモ,開発
created: 2025-01-15T10:00:00Z
updated: 2025-01-15T12:30:00Z
deleted: false
---

本文（Markdown）
```

PWA は同じ形のオブジェクトを `localStorage['koikoi.notes.v1']` に JSON配列で保持。

### 3.3 画像の扱い（クライアントごとに違う）

| クライアント | 保存先 | Markdown上の参照 |
|---|---|---|
| Mac | `~/Library/Application Support/koikoi/images/` | `![alt](images/xxx.png)` |
| iOS ネイティブ | `Documents/koikoi/images/` | 同上 |
| PWA | IndexedDB `koikoi-images`（Blob） | `![alt](img_xxxx)` |

PWAだけ参照形式が違う理由：ブラウザからローカルFSに書けないため。
`img_` プレフィックスで分岐している（`app.js` の `renderMarkdown` 参照）。

### 3.4 同期

自動同期は `SYNC.md`（2026-12-27 追加。GitHub の非公開リポジトリ + 端末側で暗号化、初期状態はオフ）。
手動の往復も引き続き使える:

JSON export/import のみ。`updated` の新しい方を採用する LWW（last-write-wins）。
画像はBase64でJSONに同梱されるので、AirDrop一発で全部移る。

### 3.5 公開フロー

```
[koikoi で書く] → [コピー] → [X / note に貼る]
```
外部API連携は**意図的に無し**。OAuthやトークン管理を持ち込まないための設計。

---

## 4. 守るべき制約（壊してはいけない）

1. **自前のサーバーを持たない**。
2. **同期（GitHub）以外の外部APIを呼ばない**。X/noteへの自動投稿はしない（トークン管理を避けるため）。
3. **保存形式は Markdown + frontmatter**。DBやバイナリ形式にしない。人が読めること。
4. **オフラインで全機能が動く**。ネット必須の機能を足さない。
5. **Apple非依存で配布できる**。PWAはApp Storeを通さない。Macは直接DL。
6. **秘密情報をリポジトリに置かない**。認証は GITHUB_TOKEN のみで完結させる。
7. **アプリ名は koikoi**。`BlackNote` は移行用の旧名としてのみ残す。

---

## 5. 既知の問題・懸念

| # | 内容 | 深刻度 | 対応方針 |
|---|---|---|---|
| 1 | 一度も実行していない。Swift/JSともにコンパイル・実行エラーが残っている可能性 | 高 | 最優先でビルド通す |
| 2 | `ditto -c -k` で作った ipa が AltStore で弾かれる可能性（Payload構造） | 中 | 失敗したら `zip -r` に変更 |
| 3 | Mac ad-hoc 署名 → 「開発元を確認できません」 | 低 | README に右クリック→開く を明記済み |
| 4 | PWA の `prompt()` が iOS スタンドアロンモードで動かない報告あり | 中 | 独自モーダルに置換する |
| 5 | `Markdown.parse` の画像判定が `![a](b)` の `)` を含むパスに弱い | 低 | 正規表現化 |
| 6 | スレッド分割がコードブロック内の改行を考慮しない | 低 | 許容（下書き用途） |
| 7 | PWA の localStorage は端末バックアップに含まれない場合がある | 中 | JSON export を定期実行する運用で担保 |
| 8 | Codespaces は Linux なので Swift ビルド不可 | 低 | ビルドは Actions に任せる（設計通り） |

---

## 6. 次にやるべきこと（優先順）

### P0 — 動かす
1. GitHub に push して Actions を緑にする
2. Mac アプリをローカルビルドして起動確認
3. PWA を Codespaces の `:8080` で開いて動作確認
4. iPhone Safari で PWA をホーム画面追加 → オフライン起動確認

### P1 — 直す
5. 上表 #1〜#4 の解消
6. iPhone 実機で IME・キーボード・セーフエリア確認

### P2 — 足す（任意）
7. X スレッドの「1件ずつコピー」UI
8. note 用に HTML で書き出す
9. タグのオートコンプリート

### やらないこと
- iCloud 直読み（スコープ外と明示された）
- 複数ユーザー / 共有
- 自動投稿

---

## 7. 用語

| 語 | 意味 |
|---|---|
| ノート | 1記事分の下書き。`Note` 構造体 |
| ゴミ箱 | `deleted: true` の論理削除状態。物理削除はMacの右クリックのみ |
| X用コピー | 280 weighted（ASCII=1, 非ASCII=2）に切り詰めた文字列 |
| スレッド用コピー | 280weighted ごとに分割し `1/N` を前置、`---` 区切りで結合 |
| frontmatter | md先頭の `---` で囲まれたYAML風メタ情報 |

---

## 8. 引き継ぎ者への最初の一歩

```bash
gh repo clone <user>/koikoi && cd koikoi
# CLAUDE.md を読む
# TASKS.md の P0 から着手
```

まず **Actions を1回走らせて、赤いところを全部洗い出す**のが最短。
`prompts/02-fix-actions.md` を Claude に貼れば、その作業を任せられる。
