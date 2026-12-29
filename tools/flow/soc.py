"""Build the images consumed by each testbench, then run its full case matrix."""
import os
import tempfile
from pathlib import Path
from .common import CLOCKS, ISA, bench, boot_rom, firmware, py, run, verilate
from .paths import BOARD_FIRMWARE, FIRMWARE, SHELL, UART_LOADER, VERILATOR
from ..boot.upload import packet

APB = ("rtl/generated/soc_map_pkg.sv", "rtl/bus/lite_pkg.sv")
SD_MODEL = "verification/soc/sdhc_model.sv"
FLASH_MODEL = "verification/soc/flash_model.sv"
CARD = (SD_MODEL, "verification/soc/sd_tb.sv")


def copy_image(src, dst):
    contents = src.read_bytes()
    if not dst.exists() or contents != dst.read_bytes():
        dst.write_bytes(contents)


def images(loader=False, legacy=False):
    out = UART_LOADER if loader else FIRMWARE / "tests" / ("legacy-uart" if legacy else "uart")
    if loader:
        rom = firmware(out, "boot", "software/boot/uart.c", isa=ISA)
        copy_image(rom / "image.mem", out / "loader.mem")
        for name in ("return_rom", "hello"):
            app = firmware(out / name, "app", f"software/examples/{name}.c", isa=ISA)
            copy_image(app / "image.bin", out / (name + ".bin"))
    else:
        src = "software/examples/hello.c"
        if legacy:
            src = os.getenv("SOURCE", "../My_frist_CPU_RV32I_20260828/Test/test_C/code/test_bubble_uart.c")
        for kind, args in (("jump", []), ("app", [src])):
            fw = firmware(out, kind, *args)
            copy_image(fw / "image.mem", out / (kind + ".mem"))
    return out


def acceptance_images():
    """Build the UART acceptance payloads without opening a device."""
    images(loader=True)
    out = BOARD_FIRMWARE
    firmware(out / "clock", "app", "software/examples/clock_probe.c", isa=ISA)
    firmware(out / "storage", "app", "software/examples/serial_storage_board.c",
             "software/bsp/sd.c", "-DCLK_HZ=100000000", isa=ISA)
    firmware(out / "storage-eeprom", "app", "software/examples/serial_storage_board.c",
             "software/bsp/sd.c", "-DCLK_HZ=100000000", "-DEEPROM_WRITE", isa=ISA)
    firmware(out / "dma", "app", "software/examples/dma_board.c",
             "software/bsp/sd.c", "-DCLK_HZ=100000000", "-DSD_DMA", isa=ISA)
    firmware(out / "dma-extra", "app", "software/examples/dma_extra_board.c", isa=ISA)
    firmware(out / "io", "app", "software/examples/io_board.c", isa=ISA)
    firmware(out / "irq", "app", "software/examples/irq_smoke.c", "-DUART_IRQ", isa=ISA)
    firmware(out / "cpu", "app", "software/examples/cpu_selftest.c",
             "software/examples/cpu_vectors.S", isa=ISA)


def uart(legacy=False):
    out = VERILATOR / ("legacy-uart" if legacy else "uart-boot")
    source = images(legacy=legacy)
    out.mkdir(parents=True, exist_ok=True)
    for name in ("app.mem", "jump.mem"):
        copy_image(source / name, out / name)
    bench(out, "uart_boot_tb", "verification/soc/uart_boot_tb.sv",
          lists=["soc"], obj="sim", args=["+bubble"] if legacy else [])
    return source


def loader():
    source = images(loader=True)
    py("tools/boot/frames.py")
    out = VERILATOR / "loader"
    out.mkdir(parents=True, exist_ok=True)
    for name in ("loader.mem", "hello.pkt", "return_rom.pkt", "bad_crc.pkt",
                 "bad_length.pkt", "bad_entry.pkt"):
        copy_image(source / name, out / name)
    exe = verilate(out, "loader_tb", "rtl/platform/davinci_loader.sv",
                   "verification/boot/loader_tb.sv", lists=["soc"])
    log = out / "sim.log"
    run(exe, cwd=out, log=log)
    print(log.read_text())
    if not any(line.startswith("PASS: G2U1") for line in log.read_text().splitlines()):
        raise ValueError("missing loader PASS")


def clock_tests(out, top, files="io_soc", flags=()):
    for hz in CLOCKS:
        bench(out, top, f"verification/soc/{top}.sv", lists=[files],
              obj=f"obj{hz}", flags=[f"-GHZ={hz}", *flags])


def irq():
    for mode, name in enumerate(("irq", "uart-irq")):
        out = VERILATOR / name
        firmware(out, "jump")
        firmware(out, "app", "software/examples/irq_smoke.c",
                 *(["-DUART_IRQ"] if mode else []), isa=ISA)
        clock_tests(out, "irq_boot_tb", "soc", [f"-GUART_IRQ=1'b{mode}"])


def io_units(names=("basic", "serial", "dma")):
    py("tools/gen_soc.py", "--check")
    for name in names:
        bench(VERILATOR / "io", name + "_tb", f"verification/peripherals/{name}_tb.sv",
              lists=["fabric", "io"], obj=name)


def io_soc(out=None):
    out = out or Path(os.getenv("IO_OUT", VERILATOR / "io-soc")).resolve()
    firmware(out, "jump")
    firmware(out, "app", "software/examples/io_smoke.c", isa=ISA)
    clock_tests(out, "io_soc_tb")
    bench(out, "io_soc_tb", "verification/soc/io_soc_tb.sv", lists=["io_soc"],
          flags=["-GDEBUG_EN=1'b1"], obj="debug")


def sd():
    out = VERILATOR / "sd"
    firmware(out, "jump")
    exe = verilate(out, "sd_tb", *CARD, lists=["io_soc"])
    for mode in ("poll", "dma"):
        firmware(out, "app", "verification/software/sd_smoke.c", "software/bsp/sd.c",
                 *(["-DSD_DMA"] if mode == "dma" else []), isa=ISA)
        run(exe, "+" + mode, cwd=out)


def flash():
    out = VERILATOR / "flash"
    app = firmware(out, "app", "software/examples/hello.c", isa=ISA)
    (out / "flash.bin").write_bytes(packet((app / "image.bin").read_bytes()))
    exe = verilate(out, "flash_tb", FLASH_MODEL, "verification/soc/flash_tb.sv", lists=["io_soc"])
    for mode in ("single", "quad"):
        firmware(out, "boot", "software/boot/uart.c", "software/boot/flash_boot.c",
                 "-DFLASH_BOOT", "-DFLASH_SLOT=0x400000u",
                 *(["-DFLASH_QUAD"] if mode == "quad" else []), isa=ISA)
        run(exe, "+" + mode, cwd=out)
        run(exe, "+" + mode, "+bad", cwd=out)
        run(exe, "+" + mode, "+override", cwd=out)
        run(exe, "+" + mode, "+override", "+bad", cwd=out)


def shell_images():
    out = SHELL
    run("sh", "tools/software/fs_build.sh", env={"FS_OUT": str(out), "FS_HZ": "100000000", "FS_FLASH_SLOT": ""})
    app = firmware(out / "app", "app", "software/examples/hello.c", "-DSHELL_RETURN", isa=ISA)
    for name, image in (("BOOT.BIN", out / "shell" / ISA / "app"), ("APP.BIN", app)):
        (out / name).write_bytes(packet((image / "image.bin").read_bytes()))
        print(out / name)


def fs():
    out = VERILATOR / "fs"
    run("sh", "tools/software/fs_build.sh",
        env={"FS_OUT": str(out), "FS_HZ": "50000000", "FS_FLASH_SLOT": "0x400000u"})
    firmware(out, "jump")
    # Create a new image even after an interrupted test.
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        card = Path(tmp) / "card.img"
        run("mkfs.fat", "-F", "32", "-s", "1", "-C", card, "65536")
        card.replace(out / "card.img")
    bench(out, "sd_tb", *CARD, lists=["io_soc"], args=["+fs"])
    firmware(out / "hello", "app", "software/examples/hello.c", "-DSHELL_RETURN", isa=ISA)
    exe = verilate(out, "sd_tb", *CARD, lists=["io_soc"], flags=["-GBOOT=1'b1"], obj="boot_obj")
    firmware(out / "interactive", "app", "software/examples/interactive.c", isa=ISA)
    overrides = {"good": (("+override=2", "+invalid_image"),),
                 "bad": (("+override=1", "+invalid_image"),),
                 "shell_input": (("+override=1",), ("+override=2",), ("+override=4",))}
    for kind in ("good", "bad", "shell", "shell_input"):
        py("tools/boot/fs_fixture.py", kind)
        run(exe, "+fs", "+" + kind, cwd=out)
        for args in overrides.get(kind, ()):
            run(exe, "+fs", "+" + kind, *args, cwd=out)
    mixed_boot()


def mixed_boot():
    """Run the 100 MHz DEBUG=1 boot policy against both SPI models."""
    out = VERILATOR / "fs-mixed"
    boot_rom(out, flash=True)
    for source in ("sd", "flash", "uart"):
        app = firmware(out / source, "app", "verification/soc/mixed_boot.c",
                       f'-DBOOT_MARKER="{source.upper()}"', isa=ISA)
        if source != "sd":
            (out / f"{source}.bin").write_bytes(packet((app / "image.bin").read_bytes()))

    exe = verilate(out, "mixed_boot_tb", SD_MODEL, FLASH_MODEL,
                   "verification/soc/mixed_boot_tb.sv", lists=["io_soc"])
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        card = Path(tmp) / "card.img"
        run("mkfs.fat", "-F", "32", "-s", "1", "-C", card, "65536")
        card.replace(out / "card.img")
    cases = {"good": ("sd-first", "force-flash"), "bad": ("sd-to-flash", "strict-sd")}
    for kind, scenarios in cases.items():
        py("tools/boot/fs_fixture.py", kind, "--mixed")
        for scenario in scenarios:
            log = out / f"{scenario}.log"
            run(exe, "+fs", f"+case={scenario}", cwd=out, log=log)
            print(log.read_text(), end="")


def rtos():
    out = VERILATOR / "rtos"
    kernel = Path(os.environ["FREERTOS_KERNEL"])
    firmware(out, "jump")
    firmware(out, "app", "software/rtos/port.c", "software/rtos/context.S",
             "software/rtos/demo.c", kernel / "tasks.c", kernel / "queue.c", kernel / "list.c",
             "-I", "software/rtos/include", "-I", kernel / "include", isa=ISA)
    clock_tests(out, "rtos_tb")
