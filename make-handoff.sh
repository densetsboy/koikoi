#!/usr/bin/env bash
set -euo pipefail

OUT="koikoi-handoff"
rm -rf "$OUT"
mkdir -p "$OUT/prompts" "$OUT/src"

# ドキュメント
cp SYNC.md README.md HANDOFF.md CLAUDE.md TASKS.md ENVIRONMENT.md \
   DECISIONS.md TROUBLESHOOTING.md MANIFEST.md STATE.json \
   make-handoff.sh "$OUT/" 2>/dev/null || true
cp prompts/*.md "$OUT/prompts/" 2>/dev/null || true

# ソース
mkdir -p "$OUT/src/Shared" "$OUT/src/Mac" "$OUT/src/iOS" "$OUT/src/PWA"
mkdir -p "$OUT/src/.devcontainer" "$OUT/src/.github/workflows"

cp project.yml              "$OUT/src/"
cp .devcontainer/devcontainer.json "$OUT/src/.devcontainer/"
cp .github/workflows/build.yml     "$OUT/src/.github/workflows/"
cp Shared/*.swift           "$OUT/src/Shared/"
cp Mac/*.swift Mac/*.entitlements  "$OUT/src/Mac/"
cp iOS/*.swift              "$OUT/src/iOS/"
cp -R Mac/Assets.xcassets    "$OUT/src/Mac/"
cp -R iOS/Assets.xcassets    "$OUT/src/iOS/"
mkdir -p "$OUT/src/tools" && cp tools/make-icons.py "$OUT/src/tools/"
cp PWA/index.html PWA/styles.css PWA/app.js PWA/sw.js PWA/sw-register.js PWA/koi.js PWA/sync.js PWA/sync-ui.js \
   PWA/manifest.webmanifest PWA/icon-*.png "$OUT/src/PWA/"

# アーカイブ
zip -r "${OUT}.zip" "$OUT" -x "*/.*" >/dev/null
echo "✅ ${OUT}.zip を作成しました"
ls -lh "${OUT}.zip"
