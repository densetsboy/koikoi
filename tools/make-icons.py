#!/usr/bin/env python3
"""ドット絵の鯉アイコンを全クライアント分まとめて書き出す。

標準ライブラリだけで動く。絵を直すときは GRID を編集して
    python3 tools/make-icons.py
を実行し、生成された PNG をコミットする。
"""
import json
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

PALETTE = {
    ".": (252, 252, 252),  # 紙
    "g": (240, 240, 240),  # 紙の方眼
    "o": (178, 42, 49),    # 赤の円
    "k": (30, 26, 20),     # 墨
    "w": (255, 253, 247),  # 白地
    "s": (222, 211, 184),  # 白地の影
    "r": (214, 74, 62),    # 緋
    "R": (172, 50, 44),    # 緋の影
    "b": (74, 70, 68),     # 墨の模様
    "f": (236, 226, 204),  # ひれ
    "d": (205, 190, 158),  # ひれの筋
}

GRID = """
................................
..................kkk...........
.................kwwwk..........
...........oooooksrrrwkk........
.........oooooookswrrrwwk.......
........ooooooookskrrrkwk.......
.......oooooooookswrrrwwk.......
......oooooookkkswwwrrwwwk......
.....ooooookkffswwbbwwwwffkk....
....oooookkfdffswrrrbbbwffdfk...
....ooookfdfffRrrrrrrbbfffdfk...
...oooookfdffkRrrrrrrwwkffdfk...
...ooookdffkkRrrrrrwwwkkffdko...
...ooookfkkksrrrrrwwwkokfkkoo...
...oooookoooksbbrwwwkoookoooo...
...ooooooooksbbbwwwkooooooooo...
...oooooooksbbwrrrkoooooooooo...
...oooookkfswwrrrrfkooooooooo...
...ooookdffsrrrrffdkooooooooo...
...ooookffkbbrrwkffkooooooooo...
...oooookkswbwwkokkoooooooooo...
....ooooookRrwkooooooooooooo....
....oooookfwwwfkoooooooooooo....
.....oooookdfffdkoooooooooo.....
......oookfdfffdfkoooooooo......
.......oookfdfffdfkkooooo.......
........ookfdfffffdfkooo........
.........ookfdfffffdfko.........
...........okfdffkffdfk.........
.............kffk.kkkffk........
..............kk.....kk.........
................................
""".split()

SIDE = 1024


def with_paper_grid():
    """紙の部分にだけ、薄い方眼を引く。"""
    return ["".join("g" if c == "." and (x % 6 == 3 or y % 6 == 3) else c for x, c in enumerate(line))
            for y, line in enumerate(GRID)]


def square():
    """端まで塗った正方形。iOS と PWA は OS 側が角を丸める。"""
    cell = SIDE // len(GRID)
    rows = []
    for line in with_paper_grid():
        row = [(*PALETTE[c], 255) for c in line for _ in range(cell)]
        rows += [row] * cell
    return rows


def rounded():
    """macOS 用。余白と角丸を画像側に持たせる。"""
    cell, margin, radius = 26, 96, 186
    inner = cell * len(GRID)
    clear = (0, 0, 0, 0)

    def inside(x, y):
        dx = max(radius - x, x - (inner - radius), 0)
        dy = max(radius - y, y - (inner - radius), 0)
        return dx * dx + dy * dy <= radius * radius

    grid = with_paper_grid()
    rows = [[clear] * SIDE for _ in range(SIDE)]
    for y in range(inner):
        for x in range(inner):
            if inside(x + 0.5, y + 0.5):
                rows[y + margin][x + margin] = (*PALETTE[grid[y // cell][x // cell]], 255)
    return rows


def resize(rows, size):
    """面積平均で縮小する。"""
    if size == SIDE:
        return rows
    ratio = SIDE / size
    spans = []
    for i in range(size):
        a, b = i * ratio, (i + 1) * ratio
        spans.append([(p, min(b, p + 1) - max(a, p)) for p in range(int(a), min(SIDE, int(b) + 1))
                      if min(b, p + 1) > max(a, p)])

    def premultiplied(px):
        return (px[0] * px[3], px[1] * px[3], px[2] * px[3], px[3])

    narrow = {}
    for y, row in enumerate(rows):
        if id(row) in narrow:
            continue
        pre = [premultiplied(px) for px in row]
        narrow[id(row)] = [tuple(sum(pre[p][c] * k for p, k in span) for c in range(4)) for span in spans]
    out = []
    for span in spans:
        lines = [(narrow[id(rows[p])], k) for p, k in span]
        row = []
        for x in range(size):
            r, g, b, a = (sum(line[x][c] * k for line, k in lines) for c in range(4))
            row.append((round(r / a), round(g / a), round(b / a), round(a / ratio ** 2)) if a else (0, 0, 0, 0))
        out.append(row)
    return out


def write_png(path, rows, alpha):
    n = 4 if alpha else 3
    raw = b"".join(b"\0" + bytes(v for px in row for v in px[:n]) for row in rows)

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    head = struct.pack(">IIBBBBB", len(rows[0]), len(rows), 8, 6 if alpha else 2, 0, 0, 0)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head)
                     + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    print(path.relative_to(ROOT))


def write_catalog(catalog, images):
    info = {"author": "xcode", "version": 1}
    for path, body in ((catalog, {"info": info}),
                       (catalog / "AppIcon.appiconset", {"images": images, "info": info})):
        path.mkdir(parents=True, exist_ok=True)
        (path / "Contents.json").write_text(json.dumps(body, indent=2) + "\n")


def main():
    assert len(GRID) == 32 and all(len(line) == 32 for line in GRID)
    flat = square()
    for size in (180, 192, 512):
        write_png(ROOT / f"PWA/icon-{size}.png", resize(flat, size), alpha=False)

    ios = ROOT / "iOS/Assets.xcassets"
    write_png(ios / "AppIcon.appiconset/icon-1024.png", flat, alpha=False)
    write_catalog(ios, [{"filename": "icon-1024.png", "idiom": "universal",
                         "platform": "ios", "size": "1024x1024"}])

    mac = ROOT / "Mac/Assets.xcassets"
    shaped = rounded()
    for size in (16, 32, 64, 128, 256, 512, 1024):
        write_png(mac / f"AppIcon.appiconset/icon-{size}.png", resize(shaped, size), alpha=True)
    write_catalog(mac, [{"filename": f"icon-{pt * scale}.png", "idiom": "mac",
                         "scale": f"{scale}x", "size": f"{pt}x{pt}"}
                        for pt in (16, 32, 128, 256, 512) for scale in (1, 2)])


if __name__ == "__main__":
    main()
