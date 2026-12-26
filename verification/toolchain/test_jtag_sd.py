"""Offline checks only. No OpenOCD or board access."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from tools.boot.jtag_sd import BASE, PREFIX, frame_for, packet


class JtagSd(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.raw = self.root/"app.bin"
        self.data = b"\x13\0\0\0\x01\x00\x00"
        self.raw.write_bytes(self.data)

    def test_binary_and_packet(self):
        self.assertEqual(frame_for(self.raw), packet(self.data))
        expected = packet(self.data, BASE+4)
        self.raw.write_bytes(expected)
        self.assertEqual(frame_for(self.raw), expected)
        for invalid in (b"", b"G2U1", expected[:-1], expected[:-1]+b"x", expected+b"x"):
            self.raw.write_bytes(invalid)
            with self.assertRaises(ValueError):
                frame_for(self.raw)

    @unittest.skipUnless(shutil.which(PREFIX+"objcopy"), "needs RV32 binutils")
    def test_load_addresses(self):
        obj = self.root/"data.o"
        elf = self.root/"app.elf"
        ihex = self.root/"app.hex"
        subprocess.run([PREFIX+"objcopy", "-I", "binary", "-O", "elf32-littleriscv",
                        "-B", "riscv", self.raw, obj], check=True)
        for addr in (BASE, BASE-4, BASE+4):
            subprocess.run([PREFIX+"ld", "-m", "elf32lriscv", "-Tdata", hex(addr),
                            "-e", hex(addr+4), obj, "-o", elf], check=True)
            subprocess.run([PREFIX+"objcopy", "-O", "ihex", elf, ihex], check=True)
            for path in (elf, ihex):
                if addr == BASE:
                    self.assertEqual(frame_for(path), packet(self.data, BASE+4))
                else:
                    with self.assertRaises(ValueError):
                        frame_for(path)
