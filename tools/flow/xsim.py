"""Run XSim from the same recursive source lists as Verilator and Vivado."""
import os
import re
import shutil
from pathlib import Path
from .common import BUILD, ROOT, CLOCKS, ISA, bench, boot_rom, run
from .fpga import modes
from .soc import io_soc


def sources(path):
    for line in (ROOT / path).read_text().splitlines():
        if line.startswith("-f "):
            yield from sources(line[3:])
        elif line.endswith(".sv"):
            yield ROOT / line


def compile_sv(out, *extra, files=None, glbl=False):
    out.mkdir(parents=True, exist_ok=True)
    if glbl:
        lib = shutil.which("xvlog")
        if not lib:
            raise ValueError("load the Vivado environment first")
        run("xvlog", Path(lib).resolve().parents[1] / "data/verilog/src/glbl.v", cwd=out)
    rtl = list(sources(f"tools/filelists/{files}.f")) if files else []
    run("xvlog", "--sv", "-i", ROOT / "rtl/core", *rtl, *(ROOT / s for s in extra), cwd=out)


def snapshot(out, top, name, expected, *, generics=None, glbl=False, logfile=None):
    params = []
    for key, value in (generics or {}).items():
        params.extend(["-generic_top", f"{key}={value}"])
    libs = ["glbl", "-L", "unisims_ver", "-L", "secureip"] if glbl else []
    run("xelab", top, *libs, *params, "-timescale", "1ns/1ps", "-s", name, cwd=out)
    if os.getenv("COMPILE_ONLY") == "1":
        return
    log = out / (logfile or name + ".log")
    log.unlink(missing_ok=True)
    run("xsim", name, "-runall", "-log", log.name, cwd=out)
    text = log.read_text(errors="replace")
    if re.search(r"^(fatal|error):|assertion failed", text, re.I | re.M):
        raise ValueError(f"XSim reported an error in {log}")
    for pattern in expected:
        if not re.search("^" + pattern, text, re.M):
            raise ValueError(f"missing {pattern} in {log}")


def forward():
    out = BUILD / "m11/forward"
    tb = "verification/core/forward_tb.sv"
    bench(out, "forward_tb", tb, lists=["core"], flags=["-Wno-TIMESCALEMOD"])
    compile_sv(out, tb, files="core")
    snapshot(out, "forward_tb", "forward_sim", ["PASS WB to EX"], logfile="xsim.log")


def dual():
    forward()
    original = BUILD / "m11/dual_verilator"
    io_soc(original)
    out = BUILD / "m11/dual"
    for isa in ("rv32i", ISA):
        shutil.copytree(original / isa, out / isa, dirs_exist_ok=True)
    compile_sv(out, "verification/soc/io_soc_tb.sv", files="io_soc")
    for name, hz, debug in (("baseline", CLOCKS[0], 0), ("fast", CLOCKS[1], 0),
                            ("debug", CLOCKS[0], 1)):
        expected = [f"PASS {hz} Hz GCC SoC"]
        if debug:
            expected.append("PASS DMA drain")
        snapshot(out, "io_soc_tb", name, expected, generics=dict(HZ=hz, DEBUG_EN=debug))


def board():
    out = BUILD / "m11/xsim"
    compile_sv(out, "rtl/debug/scan_dtm.sv", "rtl/platform/davinci_soc.sv",
               "verification/board/board_tb.sv", files="io_soc", glbl=True)
    for mode in modes():
        boot_rom(out, flash=mode == "1")
        expected = ["PASS board .*boots=2"]
        if mode == "1":
            expected.append("PASS board G2R1 UART override")
        snapshot(out, "board_tb", "board_sim" + mode, expected,
                 glbl=True, generics=dict(DEBUG_EN=mode))


def scan(kind):
    out = BUILD / ("m043" if kind == "dtm" else "m041") / "sim"
    if kind == "dtm":
        compile_sv(out, "rtl/debug/scan_dtm.sv", "verification/dtm/probe.sv",
                   "verification/dtm/tb.sv", glbl=True)
        top = "dtm_tb"
    else:
        compile_sv(out, "verification/bscan/probe.sv", "verification/bscan/probe_tb.sv", glbl=True)
        top = "probe_tb"
    snapshot(out, top, "scan", ["PASS: USER2"], glbl=True, logfile="result.log")
