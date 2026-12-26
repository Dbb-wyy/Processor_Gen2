"""Shared process, firmware and simulator helpers. All paths start at repo root."""
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build"
ISA = "rv32imc_zicsr_zifencei"
CLOCKS = (50000000, 100000000)
JOBS = os.getenv("JOBS", "3")


def run(*args, cwd=ROOT, log=None, env=None):
    kwargs = dict(cwd=cwd, check=True, env={**os.environ, **(env or {})})
    if log is None:
        subprocess.run(args, **kwargs)
        return
    log = Path(log)
    try:
        with log.open("w") as stream:
            subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT, **kwargs)
    except subprocess.CalledProcessError:
        print(log.read_text(errors="replace")[-3000:], file=sys.stderr)
        print("Full log:", log, file=sys.stderr)
        raise


def py(script, *args, **kwargs):
    run(sys.executable, ROOT / script, *args, **kwargs)


def firmware(out, kind, *args, isa="rv32i"):
    run(sys.executable, "tools/software/firmware.py", kind, *args,
        "--isa", isa, "--output", out)
    return Path(out) / isa / kind


def boot_rom(out, *, flash=False):
    work = out / "fw"
    run("sh", "tools/software/fs_build.sh",
        env={"FS_HZ": "100000000", "FS_OUT": str(work),
             "FS_FLASH_SLOT": "0x400000u" if flash else ""})
    (out / "boot.mem").write_bytes((work / ISA / "boot/image.mem").read_bytes())


def verilate(out, top, *sources, lists=(), flags=(), obj="obj", cpp=None):
    directory = out / obj
    directory.mkdir(parents=True, exist_ok=True)
    options = ["--binary", "--timing", "--assert"] if not cpp else ["--cc", "--exe", "--build"]
    files = [item for name in lists for item in ("-f", f"tools/filelists/{name}.f")]
    run("verilator", *options, "-j", JOBS, "--Mdir", directory, "--top-module", top,
        *flags, *files, *sources, *([ROOT / cpp] if cpp else []), log=out / f"{obj}.log")
    return directory / ("V" + top)


def bench(out, top, *sources, args=(), cwd=None, **kwargs):
    binary = verilate(out, top, *sources, **kwargs)
    run(binary, *args, cwd=cwd or out)
