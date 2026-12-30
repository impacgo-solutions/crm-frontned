"""Tile screenshots into contact sheets for quick visual review."""
import pathlib
from PIL import Image, ImageDraw

shots = pathlib.Path(__file__).parent / 'shots'
for size, cols, width in (('desktop', 3, 640), ('tablet', 6, 320), ('mobile', 8, 240)):
    files = sorted(shots.glob(f'{size}-*.png'))
    per = cols * 3
    for n in range(0, len(files), per):
        tiles = []
        for f in files[n:n + per]:
            im = Image.open(f).convert('RGB')
            im = im.resize((width, im.height * width // im.width))
            ImageDraw.Draw(im).text((width - 150, im.height - 14), f.stem[len(size) + 1:], fill='red')
            tiles.append(im)
        h = tiles[0].height
        sheet = Image.new('RGB', (cols * (width + 6), ((len(tiles) + cols - 1) // cols) * (h + 6)), '#888')
        for i, t in enumerate(tiles):
            sheet.paste(t, ((i % cols) * (width + 6), (i // cols) * (h + 6)))
        sheet.save(shots / f'sheet-{size}-{n // per:02}.jpg', quality=85)
print(*sorted(p.name for p in shots.glob('sheet-*')))
