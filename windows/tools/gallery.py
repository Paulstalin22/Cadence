"""Turns the self-test's PNGs into the README pictures: a labelled grid of styles, and the Away screen."""
import os
import sys
from PIL import Image, ImageDraw, ImageFont

STYLES = ["Classic", "Spotlight", "Glow", "Karaoke", "Focus", "Stack", "Terminal", "Subtitles"]


def font(size):
    for path in (r"C:\Windows\Fonts\segoeuisb.ttf", r"C:\Windows\Fonts\segoeui.ttf",
                 "/System/Library/Fonts/Helvetica.ttc", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"):
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def main(src, out):
    os.makedirs(out, exist_ok=True)
    label = font(26)
    w, h, pad, top, cols = 900, 202, 16, 44, 2
    rows = (len(STYLES) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * (w + pad) + pad, rows * (h + top + pad) + pad), (18, 18, 22))
    d = ImageDraw.Draw(sheet)
    for k, name in enumerate(STYLES):
        im = Image.open(os.path.join(src, name + ".png")).convert("RGB")
        # Trim the empty sides of the 1512-wide strip so the lyrics fill the tile.
        im = im.crop((156, 0, 1356, 340)).resize((w, int(340 * w / 1200)), Image.LANCZOS)
        x = pad + (k % cols) * (w + pad)
        y = pad + (k // cols) * (h + top + pad)
        sheet.paste(im.crop((0, (im.height - h) // 2, w, (im.height - h) // 2 + h)), (x, y + top))
        d.text((x + 2, y + 8), name, fill=(235, 235, 240), font=label)
    sheet.save(os.path.join(out, "windows-styles.png"), optimize=True)

    away = Image.open(os.path.join(src, "Away.png")).convert("RGB").resize((1280, 720), Image.LANCZOS)
    away.save(os.path.join(out, "windows-away.png"), optimize=True)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
