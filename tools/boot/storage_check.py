"""Run the M12.5 read-only EEPROM and SPI SD checks."""
import argparse
from datetime import date
from hashlib import sha256
import os
from pathlib import Path
from tempfile import mkdtemp
import time

import serial
from serial.tools.list_ports import comports

from upload import packet, upload
from tools.flow.paths import BACKUPS, BOARD_FIRMWARE, ISA


def save_eeprom_backup(original):
    base = BACKUPS / "davinci-lite/eeprom" / date.today().isoformat()
    base.mkdir(parents=True, exist_ok=True)
    folder = Path(mkdtemp(prefix="run-", dir=base))
    image = folder / "eeprom-original-1fff.bin"
    digest = sha256(original).hexdigest()
    checksum = folder / "SHA256SUMS"
    for path, data in ((image, original), (checksum, f"{digest}  {image.name}\n".encode())):
        with path.open("xb") as output:
            output.write(data)
            output.flush()
            os.fsync(output.fileno())
    if sha256(image.read_bytes()).hexdigest() != digest:
        raise OSError(f"EEPROM backup checksum failed: {image}")
    for path in (folder, *folder.parents[:5]):
        fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)
    print(f"EEPROM backup: {image}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port")
    parser.add_argument("--eeprom-write", action="store_true", help="test and restore EEPROM byte at 0x1fff")
    args = parser.parse_args()
    ports = [p.device for p in comports() if (p.vid, p.pid) in {(0x1a86, 0x7523), (0x1a86, 0x5523)}]
    if args.port is None and len(ports) != 1:
        parser.error(f"choose --port, CH340 candidates {ports}")
    name = "storage-eeprom" if args.eeprom_write else "storage"
    payload = BOARD_FIRMWARE / name / ISA / "app/image.bin"
    with serial.Serial(args.port or ports[0], 115200, timeout=3, write_timeout=15, exclusive=True) as port:
        upload(port, packet(payload.read_bytes()))
        deadline = time.monotonic() + 300
        expected = ["NO CARD PASS", "EEPROM PASS "]
        if args.eeprom_write:
            expected += ["EEPROM BACKUP ", "EEPROM RESTORE PASS ", "EEPROM WRITE READ PASS"]
        else:
            expected += ["SD WAIT", "SD INIT PASS", "MBR ", "BPB ", "SPI READ PASS"]
        original = None
        for stage in expected:
            raw = b""
            while time.monotonic() < deadline and not raw:
                raw = port.readline()
            line = raw.decode("ascii").rstrip("\r\n")
            if stage.endswith(" "):
                length = {"EEPROM PASS ": 16, "EEPROM BACKUP ": 1,
                          "EEPROM RESTORE PASS ": 1}.get(stage, 512)
                if not line.startswith(stage) or len(bytes.fromhex(line[len(stage):])) != length:
                    raise SystemExit(f"Expected {stage!r}, received {line!r}")
            elif line != stage:
                raise SystemExit(f"Expected {stage!r}, received {line!r}")
            print(line, flush=True)
            if stage == "EEPROM BACKUP ":
                original = bytes.fromhex(line[len(stage):])
                save_eeprom_backup(original)
                port.write(b"W")
            if stage == "EEPROM RESTORE PASS " and bytes.fromhex(line[len(stage):]) != original:
                raise SystemExit("EEPROM byte differs from saved backup")


if __name__ == "__main__":
    main()
