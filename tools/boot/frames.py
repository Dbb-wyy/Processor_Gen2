"""Produce valid frames and negative test vectors for the RTL testbench."""
import struct
from upload import packet,BASE,LIMIT
from tools.flow.paths import UART_LOADER

out=UART_LOADER
for name in ('hello','return_rom'):
    data=(out/(name+'.bin')).read_bytes()
    (out/(name+'.pkt')).write_bytes(packet(data))
bad=bytearray(packet(data))
bad[-1]^=1
(out/'bad_crc.pkt').write_bytes(bad)
for name,size,offset in [('bad_length',LIMIT+1,0),('bad_entry',32,0xfffffffe)]:
    (out/(name+'.pkt')).write_bytes(b'G2U1'+struct.pack('<III',size,offset,0))
for body,offset in [(b'',0),(b'\x03\0',0),(data,1),(data,len(data)),(bytes(LIMIT+1),0)]:
    try:
        packet(body,BASE+offset)
    except ValueError:
        continue
    raise AssertionError('invalid payload accepted')
