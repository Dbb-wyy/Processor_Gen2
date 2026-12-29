"""Named build tasks. Invoke from the repository root with make."""
import fcntl
import json
import os
import subprocess
import sys
import time

from .common import BUILD, ROOT, bench, py, run
from .paths import VERILATOR
from . import lifecycle, board, cpu, environment, fpga, soc, xsim, terminal, workbench


def shell(name):
    return lambda: run("sh", f"tools/{name}.sh")


# Public host actions never belong to an offline regression suite.
HOST = {
    "apps": workbench.apps, "select": workbench.select, "status": workbench.status,
    "build": workbench.build, "run": workbench.launch, "monitor": terminal.monitor,
    "dev": lambda: workbench.launch(monitor=True),
    "debug": lambda: workbench.launch(debug=True),
    "upload": workbench.upload, "flash-sd": workbench.flash_sd,
    "flash-shell": workbench.flash_shell,
    "reset": board.reset, "test-board": board.test_board,
}
MAINTENANCE = {"clean": environment.clean, "distclean": lifecycle.distclean,
               "archive": lifecycle.archive, "size": lifecycle.size}
TASKS = {
    **HOST, **MAINTENANCE,
    "test-tools": lambda: run(sys.executable, "-m", "unittest", "discover", "-s", "verification/toolchain"),
    "doctor": environment.doctor, "program": fpga.program,
    "sim": xsim.board, "sim-bscan": lambda: xsim.scan("bscan"), "sim-dtm": lambda: xsim.scan("dtm"),
    "test-forward": xsim.forward, "test-dual": xsim.dual,
    "check-jtag": lambda: py("tools/check_jtag.py"),
    "generate": lambda: py("tools/gen_soc.py"),
    "test-map": shell("checks/check_soc"),
    "test-isa": shell("checks/check_isa"),
    "test-contract": shell("checks/check_core_contract"),
    "test-layout": shell("checks/check_layout"),
    "test-dtm-cfg": shell("checks/check_dtm_cfg"),
    "test-firmware": shell("software/check_firmware"),
    "test-tap": shell("debug/check_tap"),
    "fs-images": shell("software/fs_build"),
    "test-bram": lambda: bench(VERILATOR / "bram", "bram_boundary_tb",
                               "verification/timing/bram_boundary_tb.sv"),
    "test-mul": lambda: bench(VERILATOR / "mul", "mul_probe", "verification/ex/mul_probe.sv",
                              cpp="verification/ex/check_mul.cpp"),
    "test-muldiv": lambda: bench(VERILATOR / "muldiv", "muldiv", "rtl/core/muldiv.sv",
                                 cpp="verification/muldiv/check.cpp", obj="unit"),
    "test-core": lambda: cpu.core(os.getenv("ISA", "machine")),
    "test-rvc": cpu.rvc,
    "test-memory": cpu.memory, "test-bus": cpu.bus, "test-fabric": cpu.fabric,
    "test-debug": cpu.debug,
    "test-irq-units": lambda: bench(VERILATOR / "irq-units", "irq_unit_tb", *soc.APB,
                                    "rtl/peripherals/mtimer.sv", "rtl/peripherals/plic32.sv",
                                    "verification/soc/irq_unit_tb.sv", obj="unit"),
    "test-rx": lambda: bench(VERILATOR / "uart-rx", "rx_tb", *soc.APB, "rtl/peripherals/uart_rx.sv",
                             "verification/boot/rx_tb.sv", obj="rx"),
    "test-uart": lambda: bench(VERILATOR / "uart-apb", "uart_apb_tb", *soc.APB,
                               "rtl/peripherals/uart_tx.sv", "verification/soc/uart_apb_tb.sv", obj="apb"),
    "test-irq": soc.irq, "test-io": soc.io_units, "test-io-soc": soc.io_soc,
    "test-dma": lambda: soc.io_units(["dma"]),
    "test-sd": soc.sd, "test-flash": soc.flash, "test-fs": soc.fs, "test-rtos": soc.rtos,
    "test-legacy": lambda: soc.uart(legacy=True),
    "build-shell": soc.shell_images,
    "images-m12": soc.acceptance_images,
    "images-boot": lambda: soc.images(loader=True), "images-soc": soc.images,
    "sim-boot": soc.loader, "sim-soc": soc.uart,
}
for kind in ("bscan", "dtm", "soc", "boot"):
    TASKS["build-" + kind] = lambda kind=kind: fpga.legacy(kind)
for mode in cpu.CORES:
    TASKS["core-" + mode] = lambda mode=mode: cpu.core(mode)
for kind in ("memory", "fabric", "system", "mul"):
    TASKS["ooc-" + kind] = lambda kind=kind: fpga.ooc(kind)
for stage in ("synth", "impl", "bitstream"):
    TASKS["bit" if stage == "bitstream" else stage] = lambda stage=stage: fpga.board(stage)


def expand(task, suites, stack=()):
    if task in stack:
        raise ValueError(f"recursive suite {task}")
    if task in suites:
        for entry in suites[task]:
            yield from expand(entry, suites, (*stack, task))
    elif task in TASKS:
        yield task
    else:
        raise ValueError("unknown task " + task)


def execute(task, suites):
    plan = list(expand(task, suites))
    excluded = HOST.keys() | MAINTENANCE.keys() | {"program", "generate"}
    if task in suites and (not plan or excluded.intersection(plan)):
        raise ValueError("empty suite or unexpected side effect in suite")
    if task == "test" and (os.getenv("COMPILE_ONLY") == "1" or os.getenv("DEBUG", "both") != "both"):
        raise ValueError("make test requires both configurations and simulation enabled")
    if task in MAINTENANCE:
        return MAINTENANCE[task]()
    reports = BUILD / "reports" / "regression"
    reports.mkdir(parents=True, exist_ok=True)
    report = reports / (task + ".json")
    results = []
    record = dict(plan=plan, results=results)
    if task == "test":
        record["source_sha256"] = lifecycle.source_digest()
    for name in plan:
        print(f"=== {name} ===", flush=True)
        start = time.monotonic()
        status = "FAIL"
        try:
            TASKS[name]()
            if task == "test" and len(results) + 1 == len(plan):
                if lifecycle.source_digest() != record["source_sha256"]:
                    raise ValueError("sources changed during regression; rerun make test")
            compile_only = os.getenv("COMPILE_ONLY") == "1" and name in (
                "test-forward", "test-dual", "sim", "sim-dtm", "sim-bscan")
            status = "COMPILED" if compile_only else "PASS"
        finally:
            seconds = round(time.monotonic() - start, 2)
            results.append(dict(task=name, status=status, seconds=seconds))
            report.write_text(json.dumps(record, indent=2) + "\n")
            print(f"{status} {name} ({seconds}s) | {len(results)}/{len(plan)} | {report}", flush=True)


def main():
    try:
        import yaml
    except ImportError:
        sys.exit("Install PyYAML for the Python interpreter used by Make")
    config = yaml.safe_load((ROOT / "config/flow.yaml").read_text())
    for key, value in config["defaults"].items():
        os.environ[key] = os.path.expanduser(os.getenv(key) or value)
    if len(sys.argv) != 2:
        sys.exit("Use make help or make list")
    task = sys.argv[1]
    if task in HOST:
        workbench.preferences()
    if task in ("synth", "impl", "bit", "program"):
        os.environ.setdefault("DEBUG", "1")
    # Lock the checkout itself so distclean cannot unlink a running job's lock.
    lock = os.open(ROOT, os.O_RDONLY | os.O_DIRECTORY)
    try:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError("another Gen2 command owns this checkout") from None
        execute(task, config["suites"])
    finally:
        os.close(lock)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
