"""Draws the lettering printed on a ball (white text on black, 384x128) to
kc.png beside this script. tools/make_ball_look.gd turns it into
res://assets/ball/fire_letters.res. Needs Pillow and DejaVu Sans Bold.
    python3 tools/ball_letters/make_letters.py
"""
import os
from PIL import Image, ImageDraw, ImageFont

TEXT = "K\u2665C"
W, H = 384, 128
here = os.path.dirname(os.path.abspath(__file__))
img = Image.new("L", (W, H), 0)
d = ImageDraw.Draw(img)
font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 96)
box = d.textbbox((0, 0), TEXT, font=font)
x = (W - (box[2] - box[0])) / 2 - box[0]
y = (H - (box[3] - box[1])) / 2 - box[1]
d.text((x, y), TEXT, fill=255, font=font)
img.save(os.path.join(here, "kc.png"))
print("text box", box)
