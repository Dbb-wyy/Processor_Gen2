"""Shared OpenOCD transport for the Gen2 RAM loader and SD writer."""
import os
from pathlib import Path
import shlex
import struct
import subprocess
import tempfile

if __package__:
    from .upload import BASE, LIMIT, ROOT
else:
    from upload import BASE, LIMIT, ROOT
from tools.flow.paths import DEBUG


def adapters(sysfs=Path("/sys/bus/usb/devices")):
    """Passive enumeration only. A cable does not establish FPGA identity."""
    found = []
    for device in sysfs.glob("*"):
        try:
            if ((device/"idVendor").read_text().strip() == "0403" and
                    (device/"idProduct").read_text().strip() == "6014" and
                    (device/"product").read_text().strip() == "Digilent USB Device"):
                found.append(device.name)
        except FileNotFoundError:
            continue
    return sorted(found)


def speed():
    khz = int(os.getenv("JTAG_KHZ", "1000"))
    if khz <= 0:
        raise ValueError("JTAG_KHZ must be positive")
    return khz


def load_words(path, data, addr):
    """Emit a load followed by bounded, aligned SBA readback. Paths are internal."""
    padded = data + bytes(-len(data) % 4)
    if not data or addr % 4 or addr < BASE or addr + len(padded) > BASE + LIMIT:
        raise ValueError("transfer exceeds MAIN_RAM or is unaligned")
    path.write_bytes(padded)
    lines = [f"load_image {path.relative_to(ROOT)} {addr:#x} bin"]
    for i in range(0, len(padded), 1024):
        words = " ".join(hex(w) for w, in struct.iter_unpack("<I", padded[i:i+1024]))
        lines.append(f"check_words {addr+i:#x} {{{words}}}")
    return lines


def execute(name, *configs, timeout=None, log=None):
    if len(adapters()) > 1:
        raise ValueError("multiple Digilent adapters connected, leave only the target connected")
    args = ["openocd", "-c", f"set gen2_khz {speed()}"]
    for config in configs:
        args += ["-f", config]
    log = log or DEBUG / "openocd" / f"{name}.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    try:
        result = subprocess.run(args, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                timeout=timeout)
    except subprocess.TimeoutExpired as error:
        log.write_bytes(error.output or b"")
        raise ValueError(f"OpenOCD timed out after {timeout}s. See {log}") from error
    log.write_bytes(result.stdout)
    if result.returncode or os.getenv("V") == "1":
        print(result.stdout.decode(errors="replace"))
    if result.returncode:
        raise ValueError(f"OpenOCD failed. Check USB/JTAG ownership and debug bitstream. "
                         f"No automatic reconfiguration. See {log}")
    return result.stdout


def ram_script(folder, frame, debug=False):
    # Callers validate the entire G2U1 packet before opening the adapter.
    entry = BASE + struct.unpack_from("<I", frame, 8)[0]
    lines = ["reg mstatus 0", *load_words(folder/"payload.bin", frame[16:], BASE)]
    if debug:
        lines += [f"reg pc {entry:#x}"]
    else:
        lines += [f"resume {entry:#x}", "shutdown"]
    cfg = folder/"load.cfg"
    cfg.write_text("\n".join(lines)+"\n")
    return cfg.relative_to(ROOT)


def start(frame, elf=None):
    folder = DEBUG / ("gdb" if elf is not None else "openocd")
    folder.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder, prefix="ram-") as tmp:
        cfg = ram_script(Path(tmp), frame, debug=elf is not None)
        if elf is None:
            execute("ram", "config/openocd/digilent.cfg", "config/openocd/ram.cfg", cfg)
            print(f"RAM verified, resume requested ({len(frame)-16} bytes)")
            return
        if len(adapters()) > 1:
            raise ValueError("multiple Digilent adapters connected")
        # Pipe transport keeps the debug session local. No ELF path enters Tcl.
        log = folder / "openocd.log"
        server = (f"openocd -l {shlex.quote(str(log.relative_to(ROOT)))} -c 'set gen2_khz {speed()}' "
                  f"-c 'set gen2_debug 1' -f config/openocd/digilent.cfg "
                  f"-f config/openocd/ram.cfg -f {cfg}")
        log.unlink(missing_ok=True)
        subprocess.run(["gdb-multiarch", "-nx", "-q", "-iex", "set auto-load off",
                        "-ex", f"mem {BASE:#x} {BASE+LIMIT:#x} rw",
                        "-ex", "target extended-remote | " + server, elf.resolve()],
                       cwd=ROOT, check=True)
        if not log.exists() or "accepting 'gdb' connection" not in log.read_text(errors="replace"):
            raise ValueError(f"GDB did not attach to the processor. See {log}")
