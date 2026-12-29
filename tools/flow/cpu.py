"""CPU reference comparisons, arithmetic and memory subsystem checks."""
from .common import ISA, bench, firmware, py, run, verilate
from .paths import VERILATOR

CORES = {
    "rv32i": (),
    "rv32im": ("M_EN",),
    "rv32imc": ("M_EN", "C_EN"),
    "rv32imc_queue": ("M_EN", "C_EN", "FETCH_QUEUE"),
    "machine": ("M_EN", "C_EN", "SYS_EN"),
}
TYPES = ("rtl/core/core_types_pkg.sv", "rtl/generated/soc_map_pkg.sv")


def rvc():
    out = VERILATOR / "rvc"
    exe = verilate(out, "rvc_check", "rtl/core/rv32i_pkg.sv", "rtl/core/expand16.sv",
                   "verification/rvc/rvc_check.sv", cpp="verification/rvc/check.cpp")
    run(exe, cwd=out, log=out / "actual.txt")
    py("verification/rvc/check.py", cwd=out)


def core(mode):
    if mode not in CORES:
        raise ValueError("ISA must be one of " + ", ".join(CORES))
    features = CORES[mode]
    out = VERILATOR / "core" / mode
    if "C_EN" in features:
        rvc()
    firmware(out, "jump")
    firmware(out, "app")
    if features:
        isa = ISA if mode == "machine" else mode.removesuffix("_queue")
        firmware(out, "app", "software/examples/arith.c", isa=isa)
    verilate(out, "core_tb", "verification/protocol/channel_check.sv",
             "verification/core/core_tb.sv", lists=["core"],
             flags=[f"-G{x}=1'b1" for x in features])
    py("verification/core/run.py", mode)


def memory():
    out = VERILATOR / "memory"
    for kind in ("boot", "app"):
        firmware(out, kind)
    bench(out, "local_tb", *TYPES, "rtl/memory/local_memory.sv",
          "verification/memory/local_tb.sv", cwd=out / "rv32i")
    for early in (0, 1):
        bench(out, "arbiter_tb", *TYPES, "rtl/memory/ram_arbiter.sv",
              "verification/memory/arbiter_tb.sv", flags=[f"-GEARLY_GRANT=1'b{early}"],
              obj=f"arb{early}")


def fabric():
    out = VERILATOR / "fabric"
    for kind in ("boot", "app"):
        firmware(out, kind)
    for bypass in (0, 1):
        bench(out, "fabric_tb", "verification/bus/fabric_tb.sv", lists=["fabric"],
              flags=[f"-GBYPASS=1'b{bypass}"], obj=str(bypass), cwd=out / "rv32i")


def bus():
    bench(VERILATOR / "bus", "lite_tb", *TYPES, "rtl/bus/lite_pkg.sv",
          "rtl/bus/lite_master.sv", "rtl/bus/lite_to_apb.sv", "verification/bus/lite_tb.sv")


def debug():
    bench(VERILATOR / "debug", "debug_tb", "verification/core/debug_tb.sv", lists=["core"])
    bench(VERILATOR / "debug", "dmi_tb", "verification/soc/dmi_tb.sv", lists=["io_soc"], obj="dmi")
