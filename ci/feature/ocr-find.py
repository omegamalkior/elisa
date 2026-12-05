#!/usr/bin/env python3
"""Finds a phrase on a screenshot with tesseract and prints the center of it as "x y".

usage: ocr-find.py screenshot.png "Text to find" [first|last] [x0,y0,x1,y1]
Prints nothing when the phrase is not on screen. Dark and light areas are both read
(the picture is read once as it is and once inverted)."""
import re
import subprocess
import sys

from PIL import Image, ImageOps

SCALE = 3


def words(img):
    tsv = subprocess.run(['tesseract', '-', '-', '--psm', '11', 'tsv'], input=png_bytes(img),
                         capture_output=True, check=False).stdout.decode('utf-8', 'replace')
    rows = []
    for line in tsv.splitlines()[1:]:
        parts = line.split('\t')
        if len(parts) < 12 or not parts[11].strip():
            continue
        left, top, width, height = map(int, parts[6:10])
        rows.append({'key': tuple(parts[1:5]), 'text': parts[11], 'box': (left, top, left + width, top + height)})
    return rows


def png_bytes(img):
    import io
    buffer = io.BytesIO()
    img.save(buffer, format='PNG')
    return buffer.getvalue()


def norm(text):
    return re.sub(r'[^a-z0-9]', '', text.lower())


def find(rows, phrase):
    wanted = [norm(w) for w in phrase.split() if norm(w)]
    hits = []
    for i in range(len(rows)):
        j, k, box = i, 0, None
        while k < len(wanted) and j < len(rows):
            got = norm(rows[j]['text'])
            if not got:
                j += 1
                continue
            same_line = box is None or (rows[j]['key'] == rows[i]['key'])
            if not same_line or not (got == wanted[k] or (k == len(wanted) - 1 and got.startswith(wanted[k]))
                                     or (k == 0 and len(wanted) == 1 and wanted[k] in got)):
                break
            b = rows[j]['box']
            box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]), max(box[2], b[2]), max(box[3], b[3]))
            k += 1
            j += 1
        if k == len(wanted) and box:
            hits.append(box)
    return hits


def main():
    path, phrase = sys.argv[1], sys.argv[2]
    which = sys.argv[3] if len(sys.argv) > 3 else 'first'
    region = sys.argv[4] if len(sys.argv) > 4 and sys.argv[4] else None
    img = Image.open(path).convert('L')
    ox = oy = 0
    if region:
        x0, y0, x1, y1 = map(int, region.split(','))
        img = img.crop((x0, y0, x1, y1))
        ox, oy = x0, y0
    big = img.resize((img.width * SCALE, img.height * SCALE), Image.LANCZOS)
    hits = []
    for variant in (ImageOps.invert(big), big):
        hits += find(words(variant), phrase)
    if not hits:
        return
    # one hit per place on screen, top to bottom
    hits.sort(key=lambda b: (b[1], b[0]))
    box = hits[-1] if which == 'last' else hits[0]
    x = ox + (box[0] + box[2]) // (2 * SCALE)
    y = oy + (box[1] + box[3]) // (2 * SCALE)
    print(x, y)


main()
