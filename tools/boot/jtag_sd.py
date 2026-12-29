"""Install a trusted MAIN_RAM image on the board's FAT32 SD card via OpenOCD."""
import argparse
import fcntl
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile

if __package__:
    from . import jtag
    from .upload import BASE, LIMIT, ROOT, packet
else:
    import jtag
    from upload import BASE, LIMIT, ROOT, packet
from tools.flow.paths import DEBUG, ISA, TMP

PREFIX = os.getenv("CROSS_COMPILE", "riscv64-unknown-elf-")
OUT = DEBUG / "jtag-sd"
BLOCK = 16384


def frame_for(path):
    if not path.is_file():
        raise ValueError("specify an existing IMAGE=path/to/app.elf, .hex or .bin")
    data = path.read_bytes()
    kind = path.suffix.lower()
    if not data:
        raise ValueError("empty image")
    if kind in (".elf", ".hex", ".ihex"):
        fmt = "elf32-littleriscv" if kind == ".elf" else "ihex"
        if kind == ".elf" and (data[:6] != b"\x7fELF\x01\x01" or data[16:20] != b"\x02\0\xf3\0"):
            raise ValueError("expected executable RV32 little-endian ELF")
        opts = ["-b", fmt, str(path.resolve())]
        dump = subprocess.check_output([PREFIX+"objdump", "-fh", *opts], text=True,
                                       env=dict(os.environ, LC_ALL="C"))
        entry = int(re.search(r"start address (0x[\da-f]+)", dump)[1], 16)
        sections = re.findall(r"^\s*\d+\s+\S+\s+([\da-f]+)\s+\S+\s+([\da-f]+).*\n[^\n]*\bLOAD\b", dump, re.M)
        ranges = [(int(a,16), int(n,16)) for n,a in sections if int(n,16)]
        if not ranges or min(a for a,n in ranges) != BASE or any(a+n > BASE+LIMIT for a,n in ranges):
            raise ValueError("load addresses must fit MAIN_RAM starting at 0x10000000")
        TMP.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=TMP, prefix="image-") as tmp:
            dest = Path(tmp)/"raw.bin"
            subprocess.run([PREFIX+"objcopy", "-I", fmt, "-O", "binary", path, dest], check=True)
            return packet(dest.read_bytes(), BASE if not entry and kind != ".elf" else entry)
    if kind != ".bin":
        raise ValueError("use ELF, Intel HEX or BIN")
    if not data.startswith(b"G2U1"):
        return packet(data)
    if len(data)<18 or packet(data[16:], BASE+struct.unpack_from("<I", data, 8)[0]) != data:
        raise ValueError("invalid G2U1 header or CRC")
    return data


def install(frame, shell=False, run=False):
    OUT.mkdir(parents=True, exist_ok=True)
    with (OUT/"lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        subprocess.run(["sh", "tools/software/fs_build.sh"], cwd=ROOT, check=True,
                       env=dict(os.environ, FS_WRITER="1", FS_OUT=str(OUT)))
        app = OUT / ISA / "app"
        symbols = subprocess.check_output([PREFIX+"nm", app/"image.elf"], text=True)
        box = int(re.search(r"^(\w+) B mailbox$", symbols, re.M)[1], 16)
        script = ["reg mstatus 0", f"mww {box} 0"]

        def load(name, data, addr):
            script.extend(jtag.load_words(OUT/name, data, addr))

        load("writer.bin", (app/"image.bin").read_bytes(), BASE)
        script.extend([f"resume {BASE:#x}", f"wait_state {box} 0x53440001",
                       f"mww {box+8} {int(shell)}", f"mww {box+12} {int(run)}"])
        for off in range(0, len(frame), BLOCK):
            block = frame[off:off+BLOCK]
            last = off + len(block) == len(frame)
            load(f"chunk{off//BLOCK}.bin", block, box+16)
            script.extend([f"mww {box+4} {len(block)}", f"mww {box} {2 if last else 1}",
                           "resume", f"wait_state {box} {0x53440002 if last else 0x53440001:#x}"])
        script.extend(['echo "SD CRC32 verified, restarting"', f"mww {box} 3", "resume", "sleep 850", "shutdown"])
        cfg = OUT/"transfer.cfg"
        cfg.write_text("\n".join(script)+"\n")
        jtag.execute("sd", "config/openocd/sd-writer.cfg", cfg.relative_to(ROOT))
        print(f"PASS SD {'BOOT' if shell else 'APP'}.BIN readback CRC32 ({len(frame)} bytes)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--shell", action="store_true", help="replace BOOT.BIN instead of APP.BIN")
    mode.add_argument("--run", action="store_true", help="boot APP.BIN after writing")
    args = parser.parse_args()
    try:
        install(frame_for(args.image), args.shell, args.run)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"SD install failed: {error}")
