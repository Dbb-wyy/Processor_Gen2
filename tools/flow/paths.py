"""Repository paths shared by the build and verification entry points."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build"
FIRMWARE = BUILD / "firmware"
FPGA = BUILD / "fpga"
SIM = BUILD / "sim"
DEBUG = BUILD / "debug"
REPORTS = BUILD / "reports"
LOGS = BUILD / "logs"
TMP = BUILD / "tmp"
ARTIFACTS = ROOT / "artifacts"
BACKUPS = ROOT / "backups"

ISA = "rv32imc_zicsr_zifencei"
VERILATOR = SIM / "verilator"
XSIM = SIM / "xsim"
ACCEPTANCE = ARTIFACTS / "acceptance"
BOARD_FIRMWARE = FIRMWARE / "tests/board"
UART_LOADER = FIRMWARE / "boot/uart-loader"
SHELL = FIRMWARE / "shell"


def app_directory(name, isa):
    apps = FIRMWARE / "apps"
    return (apps if isa == ISA else apps / isa) / name


def board_directory(mode):
    return FPGA / {"0": "experimental", "1": "standard"}[mode]


if __name__ == "__main__":
    import argparse

    locations = {"tmp": TMP, "fs": FIRMWARE / "tests/fs",
                 "tap": VERILATOR / "tap", "fpga": FPGA, "xsim": XSIM,
                 "board0": board_directory("0"), "board1": board_directory("1"),
                 "verilator": VERILATOR}
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("location", choices=locations)
    print(locations[parser.parse_args().location])
