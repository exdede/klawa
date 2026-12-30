#!/usr/bin/env python3
"""Put simulator screenshots side by side for a quick look.

Usage: scripts/sheet.py out.png [--bottom PX] shot.png[=label] ...   --bottom keeps only the lowest PX pixels (the keyboard).
"""
import sys
from PIL import Image, ImageDraw, ImageFont

args = sys.argv[1:]
out = args.pop(0)
bottom = int(args.pop(args.index("--bottom") + 1)) if "--bottom" in args else 0
shots = [a.partition("=") for a in args if a != "--bottom"]
font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 26)
tiles = []
for path, _, label in shots:
    im = Image.open(path).convert("RGB")
    if bottom:
        im = im.crop((0, im.height - bottom, im.width, im.height))
    im = im.resize((560, im.height * 560 // im.width), Image.LANCZOS)
    tile = Image.new("RGB", (im.width, im.height + 44), "white")
    ImageDraw.Draw(tile).text((4, 6), label or path.rsplit("/", 1)[-1][:-4], fill="black", font=font)
    tile.paste(im, (0, 44))
    tiles.append(tile)
cols = min(3 if len(tiles) != 4 else 4, len(tiles))
rows = [tiles[i:i + cols] for i in range(0, len(tiles), cols)]
heights = [max(t.height for t in r) for r in rows]
sheet = Image.new("RGB", (cols * 580 + 20, sum(heights) + 24 * len(rows) + 20), "white")
y = 20
for r, h in zip(rows, heights):
    for i, t in enumerate(r):
        sheet.paste(t, (20 + i * 580, y))
    y += h + 24
sheet.save(out)
print(out, sheet.size)
