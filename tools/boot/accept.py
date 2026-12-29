"""M12 UART checks. Use only with the G2U1 loader waiting on the board."""
import argparse
import time
import serial
from serial.tools.list_ports import comports
from upload import packet, upload
from tools.flow.paths import BOARD_FIRMWARE, ISA, UART_LOADER

def expect(port, data):
    got = port.read(len(data))
    if got != data:
        raise SystemExit(f"expected {data!r}, received {got!r}")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("test", choices=["irq", "cpu", "stream", "clock", "io", "io-reset"])
    parser.add_argument("--port")
    args = parser.parse_args()
    ports = [p.device for p in comports() if p.vid == 0x1a86 and p.pid in (0x7523, 0x5523)]
    if args.port is None and len(ports) != 1:
        parser.error(f"choose --port, CH340 candidates {ports}")
    out = BOARD_FIRMWARE / args.test.removesuffix("-reset") / ISA / "app"
    path = UART_LOADER / "hello.bin" if args.test == "stream" else out / "image.bin"
    frame = packet(path.read_bytes())
    with serial.Serial(args.port or ports[0], 115200, timeout=3, write_timeout=15, exclusive=True) as port:
        time.sleep(0.15)
        if args.test == "io-reset":
            # The running IO test accepts R only with the card removed.
            port.reset_input_buffer()
            port.write(b"R")
            expect(port, b"SOFT RESET REQUEST\r\n")
            time.sleep(1)
            upload(port, frame)
            expect(port, b"SOFT RESET PASS 2\r\nWDT FEED PASS\r\n")
            print("PASS software reset cause 2 and WDT feed")
            time.sleep(1)
            upload(port, frame)
            expect(port, b"WDT RESET PASS 4\r\n")
            print("PASS watchdog reset cause 4")
            return
        upload(port, frame)
        print(port.name, args.test, "G2U1 H/D/K", flush=True)
        if args.test == "io":
            expect(port, b"EXTERNAL RESET PASS 1\r\nTIMERS PASS PWM ON\r\nIN 7\r\n")
            print("Press and release KEY0, KEY1, then insert and remove SD.", flush=True)
            deadline = time.monotonic() + 240
            for mask in (1, 2, 4):
                seen = set()
                while time.monotonic() < deadline:
                    line = port.readline()
                    if not line:
                        continue
                    print(line, flush=True)
                    if line.startswith(b"FAIL"):
                        raise SystemExit("GPIO failure")
                    if line == b"IN 7\r\n" and len(seen) == 2:
                        break
                    if line == f"IN {7-mask}\r\n".encode():
                        seen.add("low")
                    if line == f"EDGE {mask}\r\n".encode():
                        seen.add("irq")
                else:
                    raise SystemExit(f"GPIO timeout on mask {mask}")
            print("PASS GPIO, timers and external reset. Run io-reset after PWM capture.")
        elif args.test == "irq":
            expect(port, b"READY\r\n")
            port.write(b"U")
            expect(port, b"IRQ PASS\r\n")
            print("PASS MSIP MTIP MEIP UART ID 1, three MRET")
        elif args.test == "stream":
            for _ in range(1000):
                expect(port, b"GEN2 RV32I C PASS 43\r\n")
            print("PASS 1000 consecutive lines")
        elif args.test == "clock":
            expect(port, b"START\r\n")
            start = time.monotonic()
            expect(port, b"STOP\r\n")
            elapsed = time.monotonic() - start
            print(f"100M cycles in {elapsed:.4f} s, host estimate {100/elapsed:.2f} MHz")
            if not 0.95 < elapsed < 1.05:
                raise SystemExit("unexpected CPU frequency")
        else:
            for stage in ("CSR","RV32I","M","C","TRAP","RAM","PIPE","CPU"):
                line = port.readline()
                print(repr(line), flush=True)
                if line != (stage + " PASS\r\n").encode():
                    raise SystemExit("failure at " + stage)

if __name__ == "__main__":
    main()
