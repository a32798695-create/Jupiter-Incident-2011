#!/usr/bin/env python3
"""Builds a contact sheet from frames: contact_sheet.py <dir> <out.png> <every_n> [cols] [thumb_w]"""
import sys, glob, os
from PIL import Image, ImageDraw
d, out, every = sys.argv[1], sys.argv[2], int(sys.argv[3])
cols = int(sys.argv[4]) if len(sys.argv) > 4 else 4
tw = int(sys.argv[5]) if len(sys.argv) > 5 else 400
files = sorted(glob.glob(os.path.join(d, 'f*.png')))[::every]
if not files:
    sys.exit('no frames')
im0 = Image.open(files[0]); th = int(tw * im0.height / im0.width)
rows = (len(files) + cols - 1) // cols
sheet = Image.new('RGB', (cols * tw, rows * th), (20, 20, 20))
for i, f in enumerate(files):
    im = Image.open(f).convert('RGB').resize((tw, th))
    ImageDraw.Draw(im).text((4, 2), os.path.basename(f), fill=(255, 255, 0))
    sheet.paste(im, ((i % cols) * tw, (i // cols) * th))
sheet.save(out)
print(out, len(files), 'frames')
