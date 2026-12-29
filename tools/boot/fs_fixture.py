"""Populate the generated, single-sector cluster FAT32 simulation fixture."""
import argparse
import os
import stat
import struct
from upload import packet
from tools.flow.paths import ISA, VERILATOR

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("kind", choices=("good", "bad", "shell", "shell_input"))
parser.add_argument("--mixed", action="store_true", help="populate the 100 MHz mixed boot fixture")
args = parser.parse_args()
if args.mixed and args.kind not in ("good", "bad"):
    parser.error("--mixed requires a good or bad fixture")
out = VERILATOR / ("fs-mixed" if args.mixed else "fs")
card = out/"card.img"
if out.resolve() != out or card.is_symlink() or not card.is_file():
    parser.error("expected a generated regular card.img under build")


def image(name):
    return bytearray(packet((out / name / ISA / "app/image.bin").read_bytes()))


kind = args.kind
data = image("sd" if args.mixed else "hello")
files = [(b"BOOT    BIN", data)]
if kind == "bad":
    data[-1] ^= 1
elif kind in ("shell", "shell_input"):
    if kind == "shell_input":
        data = image("interactive")
    files = [(b"BOOT    BIN", image("shell")), (b"APP     BIN", data)]
with open(card, "r+b", opener=lambda path, flags: os.open(path, flags | os.O_NOFOLLOW)) as f:
    info = os.fstat(f.fileno())
    if not stat.S_ISREG(info.st_mode) or info.st_size != 65536*1024:
        parser.error("expected the generated 64 MiB FAT32 fixture")
    header = f.read(512)
    reserved = struct.unpack_from("<H", header, 14)[0]
    fats = header[16]
    size, _, root = struct.unpack_from("<III", header, 36)
    assert root == 2 and header[13] == 1 and fats == 2
    pos = (reserved+fats*size)*512
    cluster = 3
    for index, (name, contents) in enumerate(files):
        f.seek(pos+32*index)
        f.write(struct.pack("<11sB14xHI", name, 32, cluster, len(contents)))
        f.seek(pos+(cluster-2)*512)
        f.write(contents)
        end = cluster+(len(contents)+511)//512
        for i in range(fats):
            f.seek((reserved+i*size)*512+cluster*4)
            for c in range(cluster,end):
                f.write(struct.pack("<I", c+1 if c+1<end else 0x0fffffff))
        cluster = end
    for offset in [512, 7*512]:
        f.seek(offset+488)
        f.write(struct.pack("<II",0xffffffff,cluster))
