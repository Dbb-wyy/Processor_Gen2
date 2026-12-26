"""Populate the generated, single-sector cluster FAT32 simulation fixture."""
import struct
import sys
from upload import packet, ROOT

out = ROOT/"build/fs"
def image(name):
    return bytearray(packet((out/name/"rv32imc_zicsr_zifencei/app/image.bin").read_bytes()))

kind = sys.argv[1]
data = image("hello")
files = [(b"BOOT    BIN", data)]
if kind == "bad":
    data[-1] ^= 1
elif kind in ("shell", "shell_input"):
    if kind == "shell_input":
        data = image("interactive")
    files = [(b"BOOT    BIN", image("shell")), (b"APP     BIN", data)]
with (out/"card.img").open("r+b") as f:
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
