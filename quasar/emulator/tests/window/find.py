#!/usr/bin/env python3
# Finds an image inside a screen dump (docs/APPKIT.md A5): exits 0 and
# prints "found at X Y" when every pixel of IMAGE appears in SCREEN at one
# place (colour only; alpha is ignored), 1 when it does not, 2 when a file
# cannot be read. Both are 8-bit PNG files, RGB or RGBA, not interlaced:
# what grim and Quasar's snapshots write. Standard library only.
import sys
import zlib


def read_png(path):
    with open(path, 'rb') as f:
        data = f.read()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError('not a PNG file')
    pos = 8
    width = height = ctype = None
    idat = b''
    while pos < len(data):
        n = int.from_bytes(data[pos:pos + 4], 'big')
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + n]
        pos += 12 + n
        if kind == b'IHDR':
            width = int.from_bytes(body[0:4], 'big')
            height = int.from_bytes(body[4:8], 'big')
            depth, ctype, interlace = body[8], body[9], body[12]
            if depth != 8 or ctype not in (2, 6) or interlace != 0:
                raise ValueError('only 8-bit RGB or RGBA, not interlaced')
        elif kind == b'IDAT':
            idat += body
        elif kind == b'IEND':
            break
    if width is None:
        raise ValueError('no IHDR')
    bpp = 3 if ctype == 2 else 4
    raw = zlib.decompress(idat)
    stride = width * bpp
    rows = []
    prev = bytearray(stride)
    k = 0
    for _ in range(height):
        ftype = raw[k]
        line = bytearray(raw[k + 1:k + 1 + stride])
        k += 1 + stride
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if ftype == 1:
                line[i] = (line[i] + a) & 255
            elif ftype == 2:
                line[i] = (line[i] + b) & 255
            elif ftype == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[i] = (line[i] + pred) & 255
        prev = line
        if bpp == 4:
            rgb = bytearray(width * 3)
            rgb[0::3] = line[0::4]
            rgb[1::3] = line[1::4]
            rgb[2::3] = line[2::4]
            rows.append(bytes(rgb))
        else:
            rows.append(bytes(line))
    return width, height, rows


def main():
    if len(sys.argv) != 3:
        print('usage: find.py SCREEN IMAGE', file=sys.stderr)
        return 2
    try:
        sw, sh, screen = read_png(sys.argv[1])
        iw, ih, image = read_png(sys.argv[2])
    except (OSError, ValueError, zlib.error) as e:
        print('find.py: %s' % e, file=sys.stderr)
        return 2
    if iw > sw or ih > sh:
        print('not found (the image is larger than the screen)')
        return 1
    first = image[0]
    for y in range(sh - ih + 1):
        row = screen[y]
        start = 0
        while True:
            at = row.find(first, start)
            if at < 0:
                break
            start = at + 1
            if at % 3 != 0:
                continue
            if all(screen[y + j][at:at + iw * 3] == image[j] for j in range(1, ih)):
                print('found at %d %d' % (at // 3, y))
                return 0
    print('not found')
    return 1


if __name__ == '__main__':
    sys.exit(main())
