"""Check the G2U1 loader already programmed into the target SRAM."""
from time import sleep
import serial
from serial.tools.list_ports import comports
from upload import packet,upload
from tools.flow.paths import UART_LOADER

out=UART_LOADER
ports=[p.device for p in comports() if (p.vid,p.pid) in {(0x1a86,0x7523),(0x1a86,0x5523)}]
if len(ports)!=1:
    raise SystemExit(f'Expected one CH340, got {ports}')

def expect(port,expected):
    data=port.read(len(expected))
    if data!=expected:
        raise SystemExit(f'expected {expected!r} got {data!r}')
    print(port.name,repr(data),flush=True)

with serial.Serial(ports[0],115200,timeout=2,write_timeout=3,exclusive=True) as port:
    sleep(0.1)
    port.reset_input_buffer()
    def exchange(data,reply):
        if port.write(data)!=len(data):
            raise IOError('short write')
        port.flush()
        expect(port,reply)
    for name in ('bad_length','bad_entry','bad_crc'):
        frame=(out/(name+'.pkt')).read_bytes()
        print(name)
        exchange(frame[:4],b'H')
        exchange(frame[4:16],b'D' if len(frame)>16 else b'E')
        if len(frame)>16:
            exchange(frame[16:],b'E')
    exchange(b'G2U1',b'H')
    exchange(b'\x10',b'E')  # incomplete header must time out
    for name,output in [('return_rom',b'A'),('hello',b'GEN2 RV32I C PASS 43\r\n'*3)]:
        print(name)
        upload(port,packet((out/(name+'.bin')).read_bytes()))
        expect(port,output)
        sleep(0.02)
    print('PASS: size/entry/CRC/timeout recovery, A then B in one configuration')
