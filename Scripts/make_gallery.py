"""Turn build/screenshots into the README gallery. Needs Pillow.

    bash Scripts/screenshots.sh
    python3 Scripts/make_gallery.py
"""
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw

root = Path(__file__).resolve().parents[1]
source = root / "build/screenshots"
target = root / "Documentation/Assets/screens"
target.mkdir(parents=True, exist_ok=True)

HEIGHT = 1830
WIDTH = 640
TOPS = {"menu-navigator": 780}

for path in sorted(source.glob("*-*.png")):
    name, theme = path.stem.rsplit("-", 1)
    image = Image.open(path).convert("RGB")
    # The simulator leaves a dark mark in the very corner of the frame.
    image.paste(image.getpixel((12, 12)), (0, 0, 8, 8))
    top = TOPS.get(name, 0)
    image = image.crop((0, top, image.width, top + HEIGHT))
    height = round(HEIGHT * WIDTH / image.width)
    image = image.resize((WIDTH, height), Image.LANCZOS).convert("RGBA")
    scale = 4
    mask = Image.new("L", (WIDTH * scale, height * scale))
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, WIDTH * scale - 1, height * scale - 1), 44 * scale, fill=255)
    mask = mask.resize((WIDTH, height), Image.LANCZOS)
    line = Image.new("L", (WIDTH * scale, height * scale))
    ImageDraw.Draw(line).rounded_rectangle(
        (0, 0, WIDTH * scale - 1, height * scale - 1), 44 * scale, outline=255, width=2 * scale)
    line = line.resize((WIDTH, height), Image.LANCZOS)
    border = (209, 209, 214, 255) if theme == "light" else (58, 58, 60, 255)
    image.paste(Image.new("RGBA", image.size, border), (0, 0), line)
    image.putalpha(ImageChops.multiply(image.getchannel("A"), mask))
    short = name.split("-", 1)[1] if name.startswith(("menu-", "messages-")) else name
    image.save(target / f"{short}-{theme}.webp", quality=88, method=6)
