#!/usr/bin/env python3
"""Contact sheet: cutouts painted over their outlines, to check masks by eye."""

import argparse
import json
import random
from pathlib import Path

from PIL import Image, ImageDraw

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("output", type=Path)
parser.add_argument("ids", nargs="*", help="member ids or variants/<file>; default is a random sample")
parser.add_argument("--assets", type=Path, default=Path(__file__).resolve().parents[2] / "assets" / "cutouts")
parser.add_argument("--count", type=int, default=30)
parser.add_argument("--seed", type=int, default=1)
args = parser.parse_args()

members = json.loads((args.assets / "index.json").read_text())["members"]
variants = {v["file"]: v for m in members.values() for v in m.get("variants", [])}
ids = args.ids or random.Random(args.seed).sample(sorted(members, key=int), min(args.count, len(members)))

columns, cell_w, cell_h, pad = 6, 360, 470, 30
rows = (len(ids) + columns - 1) // columns
sheet = Image.new("RGB", (columns * cell_w, rows * cell_h), "#e8e8e4")
for i, key in enumerate(ids):
    entry = variants.get(key) or members[key]
    photo = Image.open(args.assets / (entry.get("file") or f"{key}.webp")).convert("RGBA")
    cell = Image.new("RGBA", (entry["w"] + 2 * pad, entry["h"] + pad), (0, 0, 0, 0))
    ImageDraw.Draw(cell).polygon([(x + pad, y + pad) for x, y in entry["outline"]], fill="#00857c")
    cell.alpha_composite(photo, (pad, pad))
    cell.thumbnail((cell_w - 8, cell_h - 24))
    x, y = i % columns * cell_w, i // columns * cell_h
    sheet.paste(cell, (x + (cell_w - cell.width) // 2, y + cell_h - cell.height), cell)
    ImageDraw.Draw(sheet).text((x + 8, y + 8), key.split("/")[-1], fill="black")
sheet.save(args.output)
print(f"{len(ids)} cutouts -> {args.output}")
