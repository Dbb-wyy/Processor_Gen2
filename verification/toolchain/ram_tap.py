"""Exercise the production RAM load and entry point on the simulated TAP only."""
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import time

from tools.boot.jtag import ram_script
from tools.boot.upload import BASE, ROOT, packet
from tools.flow.paths import TMP, VERILATOR


def main():
    tap = VERILATOR / "tap"
    # Offset 4 skips an illegal word. Set a0=37, loop forever.
    frame = packet(struct.pack("<III", 0, 0x02500513, 0x6f), BASE+4)
    TMP.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=TMP, prefix="tap-") as tmp:
        folder = Path(tmp)
        socket = folder.relative_to(ROOT)/"tap"
        config = ram_script(folder, frame)
        path = ROOT/config
        commands = path.read_text().splitlines()
        assert commands.pop() == "shutdown"
        commands = ["gen2_require_reset", "source config/openocd/ram-access.cfg", *commands]
        commands += ["sleep 10", "halt", "echo [reg a0]",
                     "gen2_reset 4", "gen2_reset 0", "shutdown"]
        path.write_text("\n".join(commands)+"\n")
        proc = subprocess.Popen([tap/"obj/Vsim_tap", os.path.relpath(ROOT/socket, tap)], cwd=tap)
        try:
            for _ in range(100):
                if (ROOT/socket).is_socket():
                    break
                time.sleep(0.02)
            else:
                raise RuntimeError("simulated TAP unavailable")
            result = subprocess.run(["openocd", "-c", "adapter driver remote_bitbang",
                                     "-c", "remote_bitbang port 0", "-c", f"remote_bitbang host {socket}",
                                     "-f", "config/openocd/target.cfg",
                                     "-f", "config/openocd/boot-reset.cfg", "-f", config],
                                    cwd=ROOT, capture_output=True, text=True, timeout=30)
            log = result.stdout + result.stderr
            expected = ("a0 (/32): 0x00000025", "GEN2 RESET CAPABILITY G2R1",
                        "GEN2 RESET RELEASED mode=4", "GEN2 RESET RELEASED mode=0")
            if result.returncode or any(marker not in log for marker in expected):
                raise RuntimeError(log)
            print("PASS RAM readback, nonzero G2U1 entry and execution on simulated TAP")
            print("PASS production G2R1 identity and DMI reset on simulated TAP")
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait()


if __name__ == "__main__":
    main()
