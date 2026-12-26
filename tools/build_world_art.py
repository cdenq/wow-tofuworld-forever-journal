#!/usr/bin/env python3
"""Tofu Worldview fork: draws the World pages' own art, all of it original: the capital icons and rings of the Exploration map, and the Library's shelves, books, and book titles.

    python3 tools/build_world_art.py        (needs cairosvg, numpy, opencv-python, and Pillow)

Writes into addon/Journal/:
    Art/World/icons.tga       256 x 256: ten capitals in cells of 64, then the ring (tinted by the addon) and the round pin
    Art/Library/books.tga     256 x 128: eight strips of 32: four spines, a stone slab, a scroll, the gap of a missing book, and the shine of a hover. Gray, tinted by the addon
    Art/Library/wood.blp      the back of the case; Art/Library/shelf.blp: a board
    Art/Library/titles<n>.blp the titles written down a spine: the 3.3.5a client can't turn text
    BookTitles.lua            where each title is

The titles come from data/library/titles.txt: every readable item and object of the world database. A title that isn't there shows a blank spine, and its hover still names it.
"""
import io, os, struct, sys
import cairosvg, cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_world_map import dxt5, lua_text

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
JOURNAL = os.path.join(HERE, 'addon', 'Journal')

# Zone ID, the disc's color, and the drawing on it (cream unless it says otherwise), from -18 to 18.
CITIES = [
    (1519, '#1f4e8c', '<path d="M-9 8V-4h3v3h3v-6l3-4 3 4v6h3v-3h3V8z"/><path d="M-2 8V3a2 2 0 0 1 4 0v5z" fill="#1f4e8c"/><path d="M0-11v-3l4 1.5-4 1.5" fill="#ffd35c"/>'),
    (1537, '#7a4a1c', '<path d="M-11 8L-4-6l3 5 3-8 9 17z"/><path d="M-6 1H5q-1 3-4 3v2h2v2H-5V6h2V4q-3 0-3-3z" fill="#7a4a1c"/>'),
    (1657, '#4a2f86', '<path d="M-1.5 9V2q-7 1-7-4 0-3 3-4 1-5 5.5-5t5.5 5q3 1 3 4 0 5-7 4v7z"/><path d="M3-8a5 5 0 1 0 2 7 4.500 4.500 0 0 1-2-7z" fill="#4a2f86"/>'),
    (3557, '#8a2f86', '<path d="M0-12l4 8-4 13-4-13zM-7-3l2.5 4-2 7-4-6zM7-3l3.5 5-4 6-2-7z"/>'),
    (1637, '#8c1d18', '<path d="M-9 9l2-13-3-6 5 3 1-5 4 4 4-4 1 5 5-3-3 6 2 13z"/><path d="M-3 9V2l3-3 3 3v7z" fill="#8c1d18"/>'),
    (1638, '#8a4b1e', '<path d="M-10 9l2-6H8l2 6zM-7 1L-1-9l-2-3M7 1L1-9l2-3" stroke="#ffeec2" stroke-width="1.5"/><path d="M-7 2L0-9 7 2z"/><path d="M-2 2L0-3l2 5z" fill="#8a4b1e"/>'),
    (1497, '#4c2a63', '<path d="M-9 9V0q0-10 9-10T9 0v9z"/><path d="M-6 9V1q0-7 6-7t6 7v8z" fill="#4c2a63"/><path d="M-4 1l1.500-4L0-1l2.500-2L4 1zM-3.500 3h7v5h-7z"/>'),
    (3487, '#a3281c', '<path d="M-2 9V-5l2-8 2 8V9zM-8 9V1l2-6 2 6v8zM4 9V1l2-6 2 6v8z"/><path d="M-10-1Q0-9 10-1" fill="none" stroke="#ffd35c" stroke-width="1.5"/>'),
    (3703, '#2d6b74', '<path d="M-9 8V3q0-9 9-9t9 9v5z"/><path d="M-1-6v-7h2v7z" fill="#ffe28a"/><path d="M-5 8V4h2v4zM-1 8V2h2v6zM3 8V4h2v4z" fill="#2d6b74"/>'),
    (4395, '#6a3fa3', '<path d="M-10 3H10L3 10h-6z"/><path d="M-1.5 3V-7L0-12l1.5 5V3zM-7 3v-6l1.5-4L-4-3v6zM4 3v-6l1.5-4L7-3v6z"/>'),
]


def svg(body, w, h, box):
    png = cairosvg.svg2png(('<svg xmlns="http://www.w3.org/2000/svg" viewBox="%s" width="%d" height="%d">%s</svg>' % (box, w, h, body)).encode(), output_width=w, output_height=h)
    return np.array(Image.open(io.BytesIO(png)).convert('RGBA'))


def fill_clear(img):
    """Gives clear texels the color of what is near them, so a scaled edge has no dark rim."""
    a = img[..., 3:].astype(np.float32) / 255
    near = cv2.GaussianBlur(img[..., :3].astype(np.float32) * a, (0, 0), 2)
    weight = cv2.GaussianBlur(a[..., 0], (0, 0), 2)[..., None]
    rgb = np.where(a > 0, img[..., :3], np.where(weight > 1e-4, near / np.maximum(weight, 1e-4), 0))
    return np.dstack([rgb.clip(0, 255).astype(np.uint8), img[..., 3]])


def save(name, img):
    path = os.path.join(JOURNAL, 'Art', *name.split('/')) + '.blp'
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, 'wb').write(dxt5(img))


def save_tga(name, img):
    """An uncompressed 32-bit TGA, bottom row first: for art of many colors, which DXT5 blurs."""
    h, w = img.shape[:2]
    path = os.path.join(JOURNAL, 'Art', *name.split('/')) + '.tga'
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, 'wb').write(struct.pack('<3B2HB4H2B', 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8) + img[::-1, :, [2, 1, 0, 3]].tobytes())


def icons():
    sheet = np.zeros((256, 256, 4), np.uint8)
    cells = [svg('<circle r="14.6" fill="%s"/><circle r="13.6" fill="none" stroke="#1a0f08" stroke-width=".9"/><g transform="translate(0 1)" fill="#ffeec2">%s</g>' % (color, body), 64, 64, '-18 -18 36 36') for _, color, body in CITIES]
    cells.append(svg('<circle r="15.7" fill="none" stroke="#160d06" stroke-width="4.4"/><circle r="15.7" fill="none" stroke="#fff" stroke-width="3"/>', 64, 64, '-18 -18 36 36'))
    cells.append(svg('<circle r="14.500" fill="#160d06"/><circle r="11" fill="#fff"/>', 64, 64, '-18 -18 36 36'))
    for i, c in enumerate(cells):
        y, x = i // 4 * 64, i % 4 * 64
        sheet[y:y + 64, x:x + 64] = fill_clear(c)
    save_tga('World/icons', sheet)


def grain(h, w, seed, along):
    rng = np.random.default_rng(seed)
    n = np.zeros((h, w), np.float32)
    for size, much in ((along, 1.0), (along // 2, .6), (along // 4, .35)):
        # wraps at both ends, so the texture can repeat
        small = rng.normal(0, 1, (h, max(2, w // size))).astype(np.float32)
        small = np.hstack([small, small[:, :1]])
        n += cv2.resize(small, (w + w // (small.shape[1] - 1), h), interpolation=cv2.INTER_LINEAR)[:, :w] * much
    return cv2.GaussianBlur(n, (0, 0), .6)


def shelves():
    back = np.zeros((128, 128, 4), np.uint8)
    n = grain(128, 128, 4, 64)
    for c, v in enumerate((38, 24, 14)):
        back[..., c] = np.clip(v * (1 + .16 * n), 0, 255)
    for y in range(0, 128, 32):
        back[y:y + 1, :, :3] = 12, 7, 4
        back[y + 1:y + 2, :, :3] = 52, 34, 20
    back[..., 3] = 255
    save('Library/wood', back)
    board = np.zeros((32, 128, 4), np.uint8)
    n = grain(32, 128, 9, 64)
    light = np.interp(np.arange(32), [0, 2, 3, 24, 28, 31], [1.5, 1.35, 1.0, .82, .5, .35])[:, None]
    for c, v in enumerate((112, 72, 38)):
        board[..., c] = np.clip(v * light * (1 + .1 * n), 0, 255)
    board[..., 3] = 255
    save('Library/shelf', board)


def books():
    sheet = np.zeros((128, 256, 4), np.uint8)
    x = np.linspace(-1, 1, 32)
    round_ = np.clip(.5 + .62 * np.sqrt(np.clip(1 - x ** 2 * .93, 0, 1)) - .16 * x, 0, 1.15)
    for i in range(4):
        g = np.tile(round_[None, :], (128, 1)) * 205
        g *= 1 + .05 * grain(128, 32, 20 + i, 8)
        rgb = np.repeat(g[..., None], 3, 2)
        bands = [(9, 12), (112, 115)] if i == 0 else [(7, 9), (13, 15), (108, 110), (114, 116)] if i == 1 else [(10, 17), (106, 113)] if i == 2 else [(12, 13), (110, 111)]
        for a, b in bands:
            if i == 2:  # raised ribs of the same leather
                rgb[a:b] *= np.interp(np.arange(b - a), [0, 1, b - a - 1], [1.35, 1.2, .55])[:, None, None]
            else:  # gold lines
                rgb[a:b] = round_[None, :, None] * np.array([255, 214, 120])[None, None]
        rgb[:2] *= 1.25
        rgb[:, 0] *= .4
        rgb[:, -1] *= .4
        sheet[:, i * 32:i * 32 + 32, :3] = np.clip(rgb, 0, 255)
        sheet[:, i * 32:i * 32 + 32, 3] = 255
    slab = svg('<path d="M1 128V20Q1 1 16 1t15 19v108z" fill="#8d8b86"/><path d="M3.500 128V21Q3.500 4 16 4t12.500 17v107" fill="none" stroke="#6b6964" stroke-width="1.6"/><path d="M2 127V20Q2 2 16 2" fill="none" stroke="#c4c1b8" stroke-width="1.4"/>', 32, 128, '0 0 32 128')
    scroll = svg('<defs><linearGradient id="g"><stop offset="0" stop-color="#8a8276"/><stop offset=".35" stop-color="#fff"/><stop offset="1" stop-color="#787064"/></linearGradient></defs><rect x="4" y="6" width="24" height="122" fill="url(#g)"/><rect x="1.5" y="3" width="29" height="7" rx="3" fill="#6d4a26"/><rect x="1.5" y="118" width="29" height="7" rx="3" fill="#6d4a26"/>', 32, 128, '0 0 32 128')
    gap = svg('<rect x="0" y="0" width="32" height="128" fill="#050302" fill-opacity=".8"/><rect x="1.5" y="1.500" width="29" height="126" fill="none" stroke="#8a6a3e" stroke-opacity=".6" stroke-width="1.400" stroke-dasharray="6 5"/>', 32, 128, '0 0 32 128')
    shine = np.zeros((128, 32, 4), np.uint8)
    shine[..., :3] = 255, 236, 170
    shine[..., 3] = 70
    shine[:3, :, 3] = shine[-3:, :, 3] = 230
    shine[:, :2, 3] = shine[:, -2:, 3] = 230
    for i, art in enumerate((slab, scroll, gap, shine)):
        sheet[:, 128 + i * 32:160 + i * 32] = fill_clear(art) if i < 3 else art
    save_tga('Library/books', sheet)


TITLE_HIGH, LINE, SHEET = 92, 13, 1024


def titles():
    font = ImageFont.truetype(os.path.join(HERE, 'data', 'library', 'AlegreyaSans-Bold.ttf'), 12)
    for old in os.listdir(os.path.join(JOURNAL, 'Art', 'Library')):
        if old.startswith('titles'):
            os.remove(os.path.join(JOURNAL, 'Art', 'Library', old))
    out, sheet, number, x, y = [], None, 0, SHEET, 0

    def wide(s):
        return font.getlength(s)

    def lines_of(title):
        """The title in up to three lines that fit; a longer one ends in dots."""
        lines = ['']
        for word in title.split():
            trial = (lines[-1] + ' ' + word).strip()
            if lines[-1] and wide(trial) > TITLE_HIGH:
                lines.append(word)
            else:
                lines[-1] = trial
        lines = lines[:3] if len(lines) <= 3 else lines[:2] + [lines[2] + '...']
        for i, line in enumerate(lines):
            while wide(line) > TITLE_HIGH:
                line = line.rstrip('.')[:-1].rstrip() + '...'
            lines[i] = line
        return lines

    for title in open(os.path.join(HERE, 'data', 'library', 'titles.txt'), encoding='utf-8').read().split('\n'):
        if not title:
            continue
        lines = lines_of(title)
        w = LINE * len(lines) + 2
        if x + w > SHEET:
            x, y = 0, y + TITLE_HIGH + 2
            if sheet is None or y + TITLE_HIGH > SHEET:
                if sheet is not None:
                    save('Library/titles%d' % number, sheet)
                number, x, y = number + 1, 0, 0
                sheet = np.zeros((SHEET, SHEET, 4), np.uint8)
                sheet[..., :3] = 255
        flat = Image.new('L', (TITLE_HIGH, w), 0)
        draw = ImageDraw.Draw(flat)
        for i, line in enumerate(lines):
            draw.text((TITLE_HIGH / 2, 1 + LINE * i + LINE / 2), line, font=font, fill=255, anchor='mm')
        ink = np.array(flat.rotate(-90, expand=True))  # read with the head to the right, as on an English spine
        sheet[y:y + TITLE_HIGH, x:x + w, 3] = ink
        out.append('\t[%s] = { %d, %d, %d, %d },' % (lua_text(title), number, x, y, w))
        x += w
    save('Library/titles%d' % number, sheet)
    text = '-- Tofu Worldview fork: where each book\'s title is on Art\\\\Library\\\\titles<n>.blp (%d x %d, each title %d high), made by tools/build_world_art.py. Don\'t edit it: run the tool.\n-- [title] = { n, x, y, width }\n\nJournal.BOOK_TITLES = {\n%s\n}\nJournal.BOOK_TITLE_HIGH = %d\n' % (SHEET, SHEET, TITLE_HIGH, '\n'.join(out), TITLE_HIGH)
    open(os.path.join(JOURNAL, 'BookTitles.lua'), 'w', encoding='utf-8', newline='\n').write(text)
    print(len(out), 'titles on', number, 'sheets')


if __name__ == '__main__':
    icons()
    shelves()
    books()
    titles()
