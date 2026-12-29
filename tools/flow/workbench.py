"""Host-side application selection, building and explicit device actions."""
import os
from pathlib import Path
import re
import sys
import tempfile

from . import terminal
from .common import ROOT, ISA, run
from .paths import LOGS, SHELL, app_directory
from ..boot import jtag, jtag_sd
from ..boot.upload import packet

LOCAL = ROOT / ".gen2.local"
EXAMPLES = ROOT / "software/examples"
# These board acceptance programs require companion sources. Keep their special
# build flags explicit rather than guessing them from filenames.
COMPANIONS = {
    "cpu_selftest": ["software/examples/cpu_vectors.S"],
    "serial_storage_board": ["software/bsp/sd.c", "-DCLK_HZ=100000000"],
    "dma_board": ["software/bsp/sd.c", "-DCLK_HZ=100000000", "-DSD_DMA"],
}


def local():
    values = {}
    if LOCAL.exists():
        for row in LOCAL.read_text().splitlines():
            if not row.strip() or row.lstrip().startswith("#"):
                continue
            key, sep, value = row.partition("=")
            if not sep or key not in ("APP", "BAUD", "PORT", "JTAG_KHZ", "V") or key in values:
                raise ValueError(f"Invalid or duplicate setting in {LOCAL.name}: {key}")
            values[key] = value.strip()
    return values


def preferences():
    for key, value in local().items():
        if key != "APP":
            os.environ.setdefault(key, value)


def app_name(explicit=False):
    name = os.getenv("APP")
    if name is None and not explicit:
        name = local().get("APP")
    if not name:
        raise ValueError("Choose an application with make select APP=interactive or specify APP= (make apps)")
    if not re.fullmatch(r"[a-zA-Z0-9_]+", name) or not (EXAMPLES / f"{name}.c").is_file():
        raise ValueError(f"Unknown APP={name!r}. See make apps.")
    return name


def select():
    name = app_name(explicit=True)
    lines = LOCAL.read_text().splitlines() if LOCAL.exists() else []
    lines = [line for line in lines if not line.startswith("APP=")]
    with tempfile.NamedTemporaryFile(dir=LOCAL.parent, mode="w", delete=False) as tmp:
        tmp.write("\n".join([*lines, f"APP={name}", ""]))
    os.replace(tmp.name, LOCAL)
    print(f"Selected {name} in {LOCAL.name}")


def apps():
    active = local().get("APP")
    for path in sorted(EXAMPLES.glob("*.c")):
        if re.fullmatch(r"[a-zA-Z0-9_]+", path.stem):
            print("*" if active == path.stem else " ", path.stem)


def status():
    print(f"Selected APP   {local().get('APP') or '(none)'}")
    print(f"Effective APP  {os.getenv('APP', local().get('APP', '')) or '(none)'}")
    print(f"ISA            {os.getenv('ISA', ISA)}")
    print(f"JTAG USB       {', '.join(jtag.adapters()) or 'none visible'} (debug not probed)")
    try:
        ports = ", ".join(terminal.devices()) or "none visible"
    except ValueError as error:
        ports = str(error)
    print(f"CH340          {ports}")
    print(f"Terminal       PORT={os.getenv('PORT','auto')} BAUD={os.getenv('BAUD','115200')}")


def build():
    if "IMAGE" in os.environ:
        raise ValueError("build requires a source APP, not IMAGE")
    name = app_name()
    isa = os.getenv("ISA", ISA)
    out = app_directory(name, isa)
    print(f"Building {name} ({isa})", flush=True)
    run(sys.executable, "tools/software/firmware.py", "app", EXAMPLES/f"{name}.c",
        *COMPANIONS.get(name, []), "--app-name", name, "--isa", isa,
        log=None if os.getenv("V") == "1" else LOGS/"app-build.log")
    image = out/"APP.BIN"
    image.write_bytes(packet((out/"image.bin").read_bytes()))
    print(f"{image.relative_to(ROOT)} ({image.stat().st_size} bytes)", flush=True)
    return out


def source(debug=False):
    if "IMAGE" in os.environ:
        if "APP" in os.environ:
            raise ValueError("choose either APP or IMAGE")
        path = Path(os.environ["IMAGE"])
        if debug and path.suffix.lower() != ".elf":
            raise ValueError("debug requires an ELF with symbols or APP")
    else:
        path = build()/("image.elf" if debug else "APP.BIN")
    return path, jtag_sd.frame_for(path)


def launch(*, monitor=False, debug=False):
    path, frame = source(debug)

    def start():
        print(f"JTAG -> volatile RAM: {path}", flush=True)
        jtag.start(frame, path if debug else None)

    if monitor:
        terminal.monitor(start)
    else:
        start()


def flash_sd():
    auto_run = os.getenv("RUN", "0")
    if auto_run not in ("0", "1"):
        raise ValueError("RUN must be 0 or 1")
    path, frame = source()
    print(f"SD /APP.BIN <- {path}", flush=True)
    jtag_sd.install(frame, run=auto_run == "1")


def flash_shell():
    from .soc import shell_images
    if any(key in os.environ for key in ("APP", "IMAGE", "RUN")):
        raise ValueError("flash-shell only installs the project BOOT.BIN. Omit APP, IMAGE and RUN.")
    shell_images()
    print("Installing SD /BOOT.BIN only", flush=True)
    jtag_sd.install(jtag_sd.frame_for(SHELL/"BOOT.BIN"), shell=True)


def upload():
    out = build()
    port = os.getenv("PORT", "auto")
    run(sys.executable, "tools/boot/upload.py", out/"image.bin",
        *(["--port", port] if port != "auto" else []))
