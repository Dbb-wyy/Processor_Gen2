"""Exercise the GEN2 SD Shell over the on-board CH340."""
import argparse
import time

import serial
from serial.tools.list_ports import comports


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port")
    parser.add_argument("--reads", type=int, default=100)
    parser.add_argument("--seconds", type=float, default=0, help="minimum duration of the read loop")
    args = parser.parse_args()
    if args.reads < 0 or args.seconds < 0:
        parser.error("reads and seconds must be nonnegative")
    ports = [p.device for p in comports()
             if (p.vid, p.pid) in {(0x1a86, 0x7523), (0x1a86, 0x5523)}]
    if args.port is None and len(ports) != 1:
        parser.error(f"choose --port, CH340 candidates {ports}")
    with serial.Serial(args.port or ports[0], 115200, timeout=4, exclusive=True) as port:
        def run(command):
            port.write(command + b"\n")
            echo = port.readline()
            output = port.read_until(b"rv:/> ", size=120)
            if echo != command + b"\r\n" or not output.endswith(b"\r\nrv:/> "):
                raise RuntimeError(f"{command!r}: {echo!r} {output!r}")
            return output[:-len(b"\r\nrv:/> ")]

        def check(command, expected):
            actual = run(command)
            if actual != expected:
                raise RuntimeError(f"{command!r}: expected {expected!r}, got {actual!r}")

        # Boot may have printed the first prompt before opening the port.
        port.reset_input_buffer()
        check(b"invalid", b"ERR")
        print("SD BOOT AND SHELL PASS", flush=True)
        original = run(b"get")
        if original != b"GEN2 SD READ PASS":
            raise SystemExit(f"unexpected initial NOTE.TXT: {original!r}")
        try:
            check(b"put GEN2 SD WRITE CHECK", b"OK")
            check(b"get", b"GEN2 SD WRITE CHECK")
            print("FAT32 WRITE REOPEN PASS", flush=True)
        finally:
            check(b"put " + original, b"OK")
            check(b"get", original)
            print("NOTE.TXT RESTORE PASS", flush=True)
        start = time.monotonic()
        reads = 0
        while reads < args.reads or time.monotonic() - start < args.seconds:
            check(b"get", original)
            reads += 1
        print(f"{reads} repeated remount/read cycles PASS in {time.monotonic()-start:.2f}s", flush=True)
        port.write(b"boot\n")
        expected = b"boot\r\nOK\r\n"
        if port.read(len(expected)) != expected:
            raise RuntimeError("APP.BIN switch command failed")
        for _ in range(8):
            line = port.readline()
            if line != b"GEN2 RV32I C PASS 43\r\n":
                raise RuntimeError(f"APP.BIN output mismatch: {line!r}")
        print("APP.BIN RESET AND BOOT PASS", flush=True)
        port.write(b"\x03")
        returned = port.read_until(b"rv:/> ", size=120)
        if not returned.endswith(b"^C\r\nrv:/> "):
            raise RuntimeError(f"Ctrl+C return failed: {returned!r}")
        check(b"get", original)
        print("CTRL+C RETURN TO SHELL PASS")


if __name__ == "__main__":
    main()
