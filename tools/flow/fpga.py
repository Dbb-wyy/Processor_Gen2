"""Vivado batch builds, without USB access."""
import os
import random
from .common import BUILD, ROOT, boot_rom, py, run


def vivado(out, script, *args):
    out.mkdir(parents=True, exist_ok=True)
    run("vivado", "-mode", "batch", "-source", ROOT / script,
        *(["-tclargs", *args] if args else []), cwd=out)


def modes():
    debug = os.getenv("DEBUG", "both")
    if debug not in ("0", "1", "both"):
        raise ValueError("DEBUG must be 0, 1 or both")
    return ("1", "0") if debug == "both" else (debug,)


def board(stage):
    py("tools/check_jtag.py")
    for mode in modes():
        out = BUILD / "m11" / ("board" + mode)
        boot_rom(out, flash=mode == "1")
        vivado(out, "tools/board/impl.tcl", mode, stage)
        if stage != "synth":
            py("tools/board/check_reports.py", out, mode)
        if stage == "bitstream":
            vivado(out, "tools/board/bitstream.tcl")


def ooc(kind):
    scripts = {"fabric": ("m05_shell", "bus/fabric_ooc"),
               "memory": ("m05", "memory/synth"), "mul": ("mul_ooc", "ex/mul_probe")}
    args = []
    if kind == "system":
        variants = dict(rv32i="m06_opt", rv32im="m08_shell", rv32imc="m08c_shell",
                        rv32imc_queue="m08q_shell", io_soc="io_shell", debug_soc="debug_shell",
                        irq_soc="m08irq_shell", machine="m08s_shell")
        variant = os.getenv("ISA", "rv32i")
        if variant not in variants:
            raise ValueError("ISA must be one of " + ", ".join(variants))
        folder, script = variants[variant], "core/system_ooc"
        args.append(variant)
    else:
        folder, script = scripts[kind]
    out = BUILD / folder
    out.mkdir(parents=True, exist_ok=True)
    if kind != "mul":
        rng = random.Random(35)
        for name, words in (("rom", 4096), ("ram", 32768)):
            (out / (name + ".mem")).write_text("".join(
                f"{rng.getrandbits(32):08x}\n" for _ in range(words)))
    vivado(out, f"verification/{script}.tcl", *args)


def legacy(kind):
    from . import soc
    py("tools/check_jtag.py")
    if kind == "soc":
        soc.uart()
    elif kind == "boot":
        soc.images(loader=True)
    folder = {"bscan": "m041", "dtm": "m043", "soc": "m07", "boot": "m09"}[kind]
    vivado(BUILD / folder, f"tools/{kind}/build.tcl")


def check_bitstream_freshness(out, mode):
    """Check timestamps of the local FPGA and boot ROM inputs."""
    bit = out / "davinci_soc.bit"
    rom_inputs = (
        "software/boot/uart.c", "software/boot/sd_boot.c", "software/boot/boot.h",
        "software/runtime/start.S", "software/runtime/memory.c", "software/runtime/image.ld",
        "software/bsp/sd.c", "software/bsp/include/sd.h", "software/bsp/include/soc_map.h",
        "software/fs/disk.c", "software/rtos/include/string.h", "config/soc.yaml",
        "tools/software/firmware.py", "tools/software/fs_build.sh",
    )
    if mode == "1":
        rom_inputs += ("software/boot/flash_boot.c",)
    inputs = [out / "routed.dcp", out / "boot.mem", out / "synth.dcp",
              *out.glob("*.rpt"), *ROOT.glob("rtl/*/*.sv*"),
              *ROOT.glob("tools/filelists/*.f"), *ROOT.glob("tools/board/*.tcl"),
              ROOT / "rtl/platform/davinci_soc.xdc", *(ROOT / name for name in rom_inputs)]
    try:
        stamp = bit.stat().st_mtime_ns if bit.is_file() else None
        stale = stamp is None or any(path.stat().st_mtime_ns > stamp for path in inputs)
    except FileNotFoundError:
        stale = True
    if stale:
        raise ValueError(f"missing or stale bitstream; run make bit DEBUG={mode}")


def program():
    """An explicit SRAM-only command. Never entered by any regression."""
    selected = modes()
    if len(selected) != 1:
        raise ValueError("select exactly one bitstream with DEBUG=0 or DEBUG=1")
    mode = selected[0]
    out = BUILD / "m11" / ("board" + mode)
    py("tools/check_jtag.py")
    py("tools/board/check_reports.py", out, mode)
    check_bitstream_freshness(out, mode)
    vivado(out, "tools/bscan/hardware.tcl", "board" + mode)
