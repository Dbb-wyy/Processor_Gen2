"""Verify I2C DMA, UART DMA wrapping, and DMA fault recovery on the board."""
import argparse

import serial
from serial.tools.list_ports import comports

from dma_check import expect
from upload import packet, upload
from tools.flow.paths import BOARD_FIRMWARE, ISA


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port")
    args = parser.parse_args()
    ports = [p.device for p in comports()
             if (p.vid, p.pid) in {(0x1a86, 0x7523), (0x1a86, 0x5523)}]
    if args.port is None and len(ports) != 1:
        parser.error(f"choose --port, CH340 candidates {ports}")
    path = BOARD_FIRMWARE / "dma-extra" / ISA / "app/image.bin"
    with serial.Serial(args.port or ports[0], 115200, timeout=4, write_timeout=5, exclusive=True) as port:
        upload(port, packet(path.read_bytes()))
        expect(port, b"I2C DMA PASS")
        for round_number in range(8):
            for phase, start in ((b"FIRST", 0), (b"SECOND", 128)):
                expect(port, b"RING " + phase)
                port.write(bytes(((round_number*29+i*13+5) ^ (i>>2)) & 255
                                 for i in range(start, start+128)))
        expect(port, b"UART CIRCULAR PASS")
        expect(port, b"ERROR READY")
        port.write(b"c")
        expect(port, b"RECOVERY READY")
        port.write(b"\xac")
        expect(port, b"DMA ERROR RECOVERY PASS")


if __name__ == "__main__":
    main()
