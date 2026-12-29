"""Bounded host reset and read-only-media diagnostics for a G2R1 board."""
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import subprocess
from tempfile import mkdtemp
from time import monotonic

from . import terminal
from .common import ROOT, ISA, firmware
from .paths import ACCEPTANCE, BOARD_FIRMWARE
from ..boot import jtag
from ..boot.upload import packet

MODES = {"auto": 0, "shell": 1, "app": 2, "flash": 3, "uart": 4}
TRUST = ("shell", "app", "flash", "ram")
IDENTITY = b"GEN2 RESET CAPABILITY G2R1"
MANUAL = {
    "system-button": "Physical RESET",
    "user-io": "KEY0/KEY1 and visible LED behavior",
    "sd-detect": "Physical SD insertion/removal and card detection",
    "native-jtag": "Native FPGA configuration over JTAG",
    "power-cycle": "Power cycle and configuration Flash boot",
    "media-write": "SD and Flash write/verify",
}


class UART:
    def __init__(self, port, seconds):
        self.port = port
        self.seconds = seconds
        self.data = bytearray()
        self.cursor = 0

    def begin(self, launch):
        self.port.reset_input_buffer()
        terminal._capture_start(self.port, launch, self.data)

    def checkpoint(self):
        """Keep already received bytes in the log, never as the next reply."""
        pending = self.port.in_waiting
        if pending:
            chunk = self.port.read(pending)
            self.data.extend(chunk)
            if len(chunk) != pending:
                raise OSError("short UART read before probe")
        self.cursor = len(self.data)

    def send(self, data):
        self.checkpoint()
        if self.port.write(data) != len(data):
            raise OSError("short UART write")

    def expect(self, *choices, exact=False):
        stop = monotonic() + self.seconds
        search = self.cursor
        overlap = max(map(len, choices)) - 1
        while True:
            if exact:
                reply = self.data[self.cursor:]
                if not any(token.startswith(reply) for token in choices):
                    raise ValueError(f"Unexpected UART response, expected {choices!r}")
            matches = [(self.data.find(token, search), token) for token in choices]
            hits = [match for match in matches if match[0] >= 0]
            if hits:
                start, token = min(hits)
                self.cursor = start + len(token)
                return token
            if monotonic() >= stop:
                raise ValueError(f"UART timeout waiting for {choices!r}")
            search = max(self.cursor, len(self.data) - overlap)
            self.data.extend(self.port.read(min(self.port.in_waiting or 1, 4096)))


class Board:
    def __init__(self, purpose):
        self.seconds = int(os.getenv("BOARD_TIMEOUT") or "8")
        if not 1 <= self.seconds <= 60:
            raise ValueError("BOARD_TIMEOUT must be between 1 and 60 seconds")
        base = ACCEPTANCE / purpose
        base.mkdir(parents=True, exist_ok=True)
        self.path = Path(mkdtemp(prefix="run-", dir=base))
        self.results = []
        self._save()

    def jtag(self, name, commands, proof):
        adapters = jtag.adapters()
        if len(adapters) != 1:
            raise ValueError(f"Expected one Digilent adapter, found {adapters}")
        cfg = self.path / (name + ".cfg")
        cfg.write_text("\n".join(commands) + "\n")
        result = jtag.execute(name, "config/openocd/digilent.cfg", "config/openocd/target.cfg",
                              "config/openocd/boot-reset.cfg", cfg.relative_to(ROOT), timeout=self.seconds,
                              log=self.path / (name + ".openocd.log"))
        if proof not in result.splitlines():
            raise ValueError(f"OpenOCD did not confirm {proof.decode()}")

    def identify(self):
        self.jtag("identity", ["gen2_require_reset", "shutdown"], IDENTITY)

    def _uart(self, name, action):
        log = self.path / (name + ".uart.bin")
        log.touch()
        with terminal.open_port() as port:
            uart = UART(port, self.seconds)
            try:
                return action(uart)
            finally:
                log.write_bytes(uart.data)

    def reset(self, mode, name=None, probe=False):
        name = name or mode
        value = MODES[mode]

        def boot(uart):
            uart.begin(lambda: self.jtag(name, [f"gen2_reset {value}", "shutdown"],
                                         f"GEN2 RESET RELEASED mode={value}".encode()))
            if mode == "auto":
                return "Reset released. Boot selection follows the normal ROM order."
            ok = f"G2R1 {mode} OK\r\n".encode()
            fallback = f"G2R1 {mode} FALLBACK UART\r\n".encode()
            if uart.expect(ok, fallback) == fallback:
                raise ValueError(f"ROM rejected {mode}; entered UART loader")
            if probe:
                self.probe(mode, uart)
                return {"uart": "ROM UART loader and G2U1 H/E response",
                        "shell": "ROM BOOT.BIN, stock Shell prompt and pwd",
                        "app": "ROM APP.BIN, interactive banner and upper response",
                        "flash": "ROM Flash slot and flash_probe UART signature"}[mode]
            return f"ROM confirmed {mode}"

        return self._uart(name, boot)

    @staticmethod
    def probe(mode, uart):
        if mode == "uart":
            uart.send(b"G2U1")
            uart.expect(b"H", exact=True)
            uart.send(bytes(12))  # Invalid zero length, rejected before loading any RAM.
            uart.expect(b"E", exact=True)
        elif mode == "shell":
            uart.expect(b"rv:/> ")
            uart.send(b"pwd\r")
            error = b"pwd\r\nERR\r\n"
            if uart.expect(b"pwd\r\n/\r\nrv:/> ", error) == error:
                raise ValueError("Shell reported ERR for pwd")
        elif mode == "app":
            uart.expect(b"GEN2 UART | help | Ctrl+C: shell\r\napp> ")
            uart.send(b"upper gen2\r")
            uart.expect(b"upper gen2\r\nGEN2\r\napp> ")
        elif mode == "flash":
            uart.expect(b"GEN2 FLASH BOOT PASS\r\n")

    def ram(self):
        app = firmware(BOARD_FIRMWARE / "reset-ram", "app", "software/examples/hello.c", isa=ISA)
        frame = packet((app / "image.bin").read_bytes())
        cfg = jtag.ram_script(self.path, frame)
        commands = ["gen2_require_reset", "source config/openocd/ram-access.cfg", f"source {cfg}"]

        def run_probe(uart):
            uart.begin(lambda: self.jtag("ram", commands, IDENTITY))
            # hello.c repeats its signature. Require a fresh iteration after
            # readback/resume, even if the previous program was hello as well.
            uart.checkpoint()
            uart.expect(b"GEN2 RV32I C PASS 43\r\n")
            return "JTAG RAM readback and fixed hello UART signature"

        return self._uart("ram", run_probe)

    def _save(self, status="RUNNING", active=None):
        # A killed process must leave either the old or the new complete JSON.
        report = self.path / "report.json"
        scratch = report.with_suffix(".tmp")
        scratch.write_text(json.dumps({"time_utc": datetime.now(timezone.utc).isoformat(),
                                       "status": status, "active": active,
                                       "results": self.results}, indent=2) + "\n")
        scratch.replace(report)

    def finish(self):
        statuses = {row["status"] for row in self.results}
        passed = "PASS" in statuses and statuses <= {"PASS", "MANUAL"}
        self._save("PASS" if passed else "FAIL")
        return passed

    def record(self, item, status, detail, seconds=0):
        logs = {suffix: str(path.relative_to(self.path)) for suffix in ("openocd.log", "uart.bin")
                if (path := self.path / f"{item}.{suffix}").exists()}
        self.results.append(dict(item=item, status=status, detail=detail, seconds=seconds, logs=logs))
        self._save()
        print(f"{status} {item} | {detail}", flush=True)

    def check(self, item, operation):
        self._save(active=item)
        start = monotonic()
        try:
            detail = operation()
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            self.record(item, "FAIL", str(error), round(monotonic() - start, 2))
            return False
        self.record(item, "PASS", detail or "Gen2 FPGA and G2R1 DMI identified",
                    round(monotonic() - start, 2))
        return True


def reset():
    mode = os.getenv("MODE") or "auto"
    if mode not in MODES:
        raise ValueError(f"MODE must be one of {', '.join(MODES)}")
    board = Board("reset")
    print(board.path / "report.json", flush=True)
    board.check(mode, lambda: board.reset(mode))
    if not board.finish():
        raise ValueError("Board reset failed")


def test_board():
    value = os.getenv("BOARD_TRUST", "")
    trusted = set(value.split(",")) if value else set()
    if not trusted.issubset(TRUST):
        raise ValueError(f"BOARD_TRUST must be a comma-separated subset of {','.join(TRUST)}")
    board = Board("test-board")
    print(board.path / "report.json", flush=True)
    identity = board.check("identity", board.identify)
    recovered = False
    for name in ("uart", *TRUST):
        if name != "uart" and name not in trusted:
            board.record(name, "MANUAL", f"Enable BOARD_TRUST={name} after verifying the test image")
        elif not identity:
            board.record(name, "BLOCKED", "Target identity check failed")
        else:
            op = board.ram if name == "ram" else lambda: board.reset(name, probe=True)
            if not board.check(name, op) and not recovered:
                recovered = True
                board.check("recovery", lambda: board.reset("uart", name="recovery", probe=True))
    for name, detail in MANUAL.items():
        board.record(name, "MANUAL", detail)
    if not board.finish():
        raise ValueError("Board test failed. See report.json for the original failure and any recovery.")
