"""Load M12.6 and verify simultaneous UART DMA and the SD sector round trip."""
import argparse
import time

import serial
from serial.tools.list_ports import comports

from upload import packet, upload
from tools.flow.paths import BOARD_FIRMWARE, ISA


def expect(port, expected):
    actual = port.readline()
    print(repr(actual), flush=True)
    if actual != expected + b"\r\n":
        raise SystemExit(f"expected {expected!r}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port")
    args = parser.parse_args()
    ports = [p.device for p in comports()
             if (p.vid, p.pid) in {(0x1a86, 0x7523), (0x1a86, 0x5523)}]
    if args.port is None and len(ports) != 1:
        parser.error(f"choose --port, CH340 candidates {ports}")
    image = BOARD_FIRMWARE / "dma" / ISA / "app/image.bin"
    with serial.Serial(args.port or ports[0], 115200, timeout=4, write_timeout=5, exclusive=True) as port:
        upload(port, packet(image.read_bytes()))
        expect(port, b"DMA READY")
        time.sleep(0.002)
        port.write(bytes((13*i+7)&255 for i in range(2048)))
        if port.read(2048) != bytes((19*i+31)&255 for i in range(2048)):
            raise SystemExit("UART DMA TX data mismatch")
        expect(port, b"UART DMA CPU PASS")
        expect(port, b"SD WAIT")
        port.timeout = 300
        expect(port, b"SCRATCH BACKUP ZERO PASS")
        port.timeout = 10
        expect(port, b"SCRATCH RESTORE PASS")
        line = port.readline()
        print(repr(line), flush=True)
        if line != b"SPI DMA WRITE READ PASS\r\n":
            raise SystemExit("SPI DMA write/read test failed")


if __name__ == "__main__":
    main()
