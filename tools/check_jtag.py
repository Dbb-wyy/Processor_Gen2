"""Offline regression checks for known literal commands, not a Tcl interpreter."""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
def check(path, content):
    commands = [s.strip() for s in content.splitlines()
                if s.strip() and not s.lstrip().startswith('#')]
    if path == 'tools/flow/package.tcl':
        if commands != ['write_cfgmem -format mcs -size 16 -interface SPIx1 -loadbit "up 0x0 davinci_soc.bit" -file standard.mcs']:
            raise ValueError(f'{path}: unexpected offline packaging command')
        return
    for line in commands:
        if re.search(r'efuse|cfgmem|jtag_disable|disable_jtag|fuse_cntl|bitstream\.readback\.security|program_hw_spi|jprogram|ftdi_eeprom', line, re.I):
            raise ValueError(f'{path}: review programming or security setting: {line}')
    ir = [s for s in commands if re.search(r'\b(irscan|set_ir)\b', s)]
    if ir != allowed.get(path, []):
        raise ValueError(f'{path}: unexpected JTAG IR commands: {ir}')
    writes = [s for s in commands if re.search(r'\bprogram_hw_devices\b',s)]
    if writes != (['program_hw_devices $dev'] if path == 'tools/bscan/hardware.tcl' else []):
        raise ValueError(f'{path}: review device programming commands')

allowed = {'tools/soc/read_tx.cfg':['irscan gen2.tap 0x03'],
           'tools/bscan/sample_io.cfg':['irscan gen2.tap 0x09','irscan gen2.tap 0x01','irscan gen2.tap 0x09'],
           'tools/bscan/scan.cfg':['irscan gen2.tap 0x03'],
           'tools/dtm/scan.cfg':['irscan gen2.tap 0x03','irscan gen2.tap 0x22'],
           'config/openocd/xc7-dtm.cfg':['riscv set_ir idcode 0x09',
                                         'riscv set_ir dtmcs 0x03',
                                         'riscv set_ir dmi 0x22']}
try:
    for path in allowed:
        if not (root/path).is_file():
            raise ValueError(f'missing {path}')
    for folder in ('config', 'tools', 'verification', 'rtl'):
        for file in (root/folder).rglob('*'):
            if file.suffix in {'.cfg','.tcl','.xdc'}:
                check(file.relative_to(root).as_posix(), file.read_text())
except ValueError as error:
    sys.exit(str(error))
print('PASS: static JTAG command checks')
