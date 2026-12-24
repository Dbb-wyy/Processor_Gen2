"""M12 UART checks. Use only with the G2U1 loader waiting on the board."""
import argparse
import time
import serial
from serial.tools.list_ports import comports
from upload import ROOT, packet, upload

def expect(port, data):
    got = port.read(len(data))
    if got != data:
        raise SystemExit(f"expected {data!r}, received {got!r}")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("test", choices=["irq", "cpu", "stream", "clock"])
    parser.add_argument("--port")
    args = parser.parse_args()
    ports = [p.device for p in comports() if p.vid == 0x1a86 and p.pid in (0x7523, 0x5523)]
    if args.port is None and len(ports) != 1:
        parser.error(f"choose --port, CH340 candidates {ports}")
    out = ROOT / "build/m12" / args.test / "rv32imc_zicsr_zifencei/app"
    path = ROOT / "build/m09/hello.bin" if args.test == "stream" else out / "image.bin"
    frame = packet(path.read_bytes())
    with serial.Serial(args.port or ports[0], 115200, timeout=3, write_timeout=15, exclusive=True) as port:
        time.sleep(0.15)
        upload(port, frame)
        print(port.name, args.test, "G2U1 H/D/K", flush=True)
        if args.test == "irq":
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
