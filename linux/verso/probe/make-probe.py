# Verso's HEIC probe (linux/verso/probe/, ARCHITECTURE.md, "Through the drive"): a 16 by 16 picture of pure red in the
# colour space of a profile made here, whose red and blue primaries are sRGB's blue and red. A decoder that applies
# colour profiles hands it back blue; one that ignores them, red. Writes probe.png; heif-enc (libheif's tools, with an
# HEVC encoder: on Fedora RPM Fusion's libheif-freeworld) makes probe.heic of it.
#   python3 make-probe.py && heif-enc -q 90 -o probe.heic probe.png
import struct, zlib

def s15(value):
    return struct.pack('>i', round(value * 65536))

def xyz(x, y, z):
    return b'XYZ \0\0\0\0' + s15(x) + s15(y) + s15(z)

def text_description(text):
    ascii = text.encode('ascii') + b'\0'
    return b'desc\0\0\0\0' + struct.pack('>I', len(ascii)) + ascii + b'\0' * 4 + b'\0' * 4 + b'\0' * 2 + b'\0' + b'\0' * 67

def text(text):
    return b'text\0\0\0\0' + text.encode('ascii') + b'\0'

identity_curve = b'curv\0\0\0\0' + struct.pack('>I', 0)
# sRGB's primaries adapted to D50, as ICC profiles carry them; red and blue swapped.
srgb_red, srgb_green, srgb_blue = (0.4361, 0.2225, 0.0139), (0.3851, 0.7169, 0.0971), (0.1431, 0.0606, 0.7141)
tags = [
    (b'desc', text_description('Verso HEIC probe, red and blue swapped')),
    (b'cprt', text('No copyright, use freely')),
    (b'wtpt', xyz(0.9642, 1.0, 0.8249)),
    (b'rXYZ', xyz(*srgb_blue)),
    (b'gXYZ', xyz(*srgb_green)),
    (b'bXYZ', xyz(*srgb_red)),
    (b'rTRC', identity_curve),
    (b'gTRC', identity_curve),
    (b'bTRC', identity_curve),
]
table_size = 4 + 12 * len(tags)
offset = 128 + table_size
table, data = struct.pack('>I', len(tags)), b''
for signature, body in tags:
    while (offset + len(data)) % 4:
        data += b'\0'
    table += signature + struct.pack('>II', offset + len(data), len(body))
    data += body
size = 128 + table_size + len(data)
header = (struct.pack('>I', size) + b'\0\0\0\0' + struct.pack('>I', 0x02100000) + b'mntrRGB XYZ ' + b'\0' * 12 + b'acsp'
          + b'\0' * 4 + b'\0' * 4 + b'\0' * 4 + b'\0' * 4 + b'\0' * 8 + b'\0' * 4 + s15(0.9642) + s15(1.0) + s15(0.8249)
          + b'\0' * 4 + b'\0' * 16 + b'\0' * 28)
assert len(header) == 128
profile = header + table + data

def chunk(kind, body):
    return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body) & 0xffffffff)

rows = b''.join(b'\0' + bytes([255, 0, 0]) * 16 for _ in range(16))
png = (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', 16, 16, 8, 2, 0, 0, 0))
       + chunk(b'iCCP', b'probe\0\0' + zlib.compress(profile)) + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))
open('probe.png', 'wb').write(png)
