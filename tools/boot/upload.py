"""G2U1 loader for trusted flat binaries linked at MAIN_RAM_BASE."""
import argparse
from pathlib import Path
import struct
import sys
import zlib
import yaml

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from tools.flow.paths import ROOT

BASE,LIMIT,_=yaml.safe_load((ROOT/'config/soc.yaml').read_text())['regions']['MAIN_RAM']

def packet(data,entry=BASE):
    offset=entry-BASE
    if not 2<=len(data)<=LIMIT or offset%2 or not 0<=offset<=len(data)-2:
        raise ValueError('invalid RAM image length or entry')
    if data[offset]&3==3 and len(data)-offset<4:
        raise ValueError('truncated first instruction')
    prefix=struct.pack('<II',len(data),offset)
    return b'G2U1'+prefix+struct.pack('<I',zlib.crc32(prefix+data))+data

def upload(port,frame):
    def send(buf,ack):
        if port.write(buf)!=len(buf):
            raise IOError('short serial write')
        port.flush()
        got=port.read(1)
        if got!=ack:
            raise IOError(f'expected {ack!r}, got {got!r}')
    port.reset_input_buffer()
    send(frame[:4],b'H')
    send(frame[4:16],b'D')
    send(frame[16:],b'K')

if __name__=='__main__':
    import serial
    from serial.tools.list_ports import comports
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('binary',type=Path)
    parser.add_argument('--entry',type=lambda s:int(s,0),default=BASE)
    parser.add_argument('--port')
    parser.add_argument('--expect',help='match initial ASCII application output')
    args=parser.parse_args()
    frame=packet(args.binary.read_bytes(),args.entry)
    if not args.port:
        ports=[p.device for p in comports() if (p.vid,p.pid) in {(0x1a86,0x7523),(0x1a86,0x5523)}]
        if len(ports)!=1:
            parser.error(f'choose --port, CH340 candidates {ports}')
        args.port=ports[0]
    with serial.Serial(args.port,115200,timeout=2,write_timeout=20,exclusive=True) as port:
        upload(port,frame)
        print(f'ACK {len(frame)-16} payload bytes on {port.name}')
        if args.expect:
            expected=args.expect.encode('ascii')
            got=port.read(len(expected))
            if got!=expected:
                raise SystemExit(f'application output mismatch: {got!r}')
            print(repr(got))
