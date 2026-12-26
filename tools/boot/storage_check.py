"""Run the M12.5 read-only EEPROM and SPI SD checks."""
import argparse
import time

import serial
from serial.tools.list_ports import comports

from upload import ROOT, packet, upload


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port")
    args = parser.parse_args()
    ports = [p.device for p in comports() if (p.vid, p.pid) in {(0x1a86, 0x7523), (0x1a86, 0x5523)}]
    if args.port is None and len(ports) != 1:
        parser.error(f"choose --port, CH340 candidates {ports}")
    payload = ROOT / "build/m125/rv32imc_zicsr_zifencei/app/image.bin"
    with serial.Serial(args.port or ports[0], 115200, timeout=3, write_timeout=15, exclusive=True) as port:
        upload(port, packet(payload.read_bytes()))
        deadline = time.monotonic() + 300
        expected = ["NO CARD PASS", "EEPROM PASS ", "SD WAIT", "SD INIT PASS", "MBR ", "BPB ", "SPI READ PASS"]
        for stage in expected:
            raw = b""
            while time.monotonic() < deadline and not raw:
                raw = port.readline()
            line = raw.decode("ascii").rstrip("\r\n")
            if stage.endswith(" "):
                length = 16 if stage.startswith("EEPROM") else 512
                if not line.startswith(stage) or len(bytes.fromhex(line[len(stage):])) != length:
                    raise SystemExit(f"Expected {stage!r}, received {line!r}")
            elif line != stage:
                raise SystemExit(f"Expected {stage!r}, received {line!r}")
            print(line, flush=True)


if __name__ == "__main__":
    main()
