"""Puts captions on raw app screenshots: add_captions.py RAW_DIR OUT_DIR"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

CAPTIONS = {
    "1-videos": ("Compress big videos", "See the space you save. Results vary."),
    "2-library": ("Find what’s filling\nyour iPhone", "Then shrink only what you choose"),
    "3-compare": ("Compress photos", "Compare before and after"),
    "4-formats": ("Convert video,\naudio and photos", "MP4, MP3, JPEG, HEIC, GIF and more"),
    "5-privacy": ("Remove location\nand metadata", "Your files are never uploaded"),
}
IPAD_TEXT = {"2-library": ("Find what’s filling\nyour iPad", "Then shrink only what you choose")}
FONT = "/System/Library/Fonts/SFNS.ttf"
BACKGROUND, TITLE, SUBTITLE = (28, 74, 150), (255, 255, 255), (208, 224, 250)


def font(size, weight):
    face = ImageFont.truetype(FONT, size)
    face.set_variation_by_name(weight)
    return face


def compose(raw, title, subtitle):
    width, height = raw.size
    canvas = Image.new("RGB", raw.size, BACKGROUND)
    draw = ImageDraw.Draw(canvas)
    pad = width / height > 0.6
    unit = width * (0.78 if pad else 1)
    title_font, sub_font = font(int(unit * 0.095), "Bold"), font(int(unit * 0.046), "Medium")

    y = int(height * 0.045)
    spacing = int(unit * 0.012)
    box = draw.multiline_textbbox((width / 2, y), title, font=title_font, anchor="ma", align="center", spacing=spacing)
    draw.multiline_text((width / 2, y), title, font=title_font, fill=TITLE, anchor="ma", align="center", spacing=spacing)
    y = box[3] + int(unit * 0.035)
    draw.text((width / 2, y), subtitle, font=sub_font, fill=SUBTITLE, anchor="ma")

    subtitle_bottom = draw.textbbox((width / 2, y), subtitle, font=sub_font, anchor="ma")[3]
    top = max(int(height * 0.18), subtitle_bottom + int(unit * 0.05))
    shot_width = int(width * 0.86)
    shot = raw.resize((shot_width, int(height * shot_width / width)), Image.LANCZOS)
    mask = Image.new("L", shot.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, *shot.size), radius=int(width * (0.03 if pad else 0.09)), fill=255)
    canvas.paste(shot, ((width - shot_width) // 2, top), mask)
    return canvas


raw_dir, out_dir = sys.argv[1:3]
os.makedirs(out_dir, exist_ok=True)
for name, text in CAPTIONS.items():
    path = f"{raw_dir}/{name}.png"
    if not os.path.exists(path):
        print("missing", path)
        continue
    raw = Image.open(path).convert("RGB")
    if raw.width > 2000:
        text = IPAD_TEXT.get(name, text)
    compose(raw, *text).save(f"{out_dir}/{name}.png")
