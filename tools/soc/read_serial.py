"""Receive complete frames from a unique CH340, ignoring only the initial fragment."""
import argparse
import time
from serial import Serial
from serial.tools.list_ports import comports

parser = argparse.ArgumentParser()
parser.add_argument('--lines', type=int, default=2)
args = parser.parse_args()
if args.lines < 1:
    parser.error('positive line count required')
ports = [p.device for p in comports() if (p.vid, p.pid) in {(0x1a86,0x7523),(0x1a86,0x5523)}]
if len(ports) != 1:
    raise SystemExit(f'Expected one CH340 serial port. Found {ports}')
expected = b'GEN2 RV32I C PASS 43\r\n'
with Serial(ports[0], 115200, timeout=1, exclusive=True) as port:
    print(port.name, '115200 8N1')
    port.reset_input_buffer()
    start = time.monotonic()
    # The port can open in the middle of a frame. Start at an LF boundary.
    first = port.read_until(b'\n', 128)
    print('sync:', repr(first))
    if not first.endswith(b'\n'):
        raise SystemExit('no initial line boundary')
    for i in range(args.lines):
        data = port.read_until(b'\n', 128)
        if data != expected:
            raise SystemExit(f'line {i+1}: {data!r}')
        if i in (0, args.lines-1):
            print(i+1, repr(data))
    print(f'PASS: {args.lines} consecutive UART lines in {time.monotonic()-start:.3f} s')
