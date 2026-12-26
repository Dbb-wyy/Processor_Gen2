"""Exercise serial discovery and terminal I/O without an FPGA."""
from importlib.util import find_spec
import os
import pty
from select import select
import subprocess
import sys
import termios
from time import monotonic
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from tools.flow import terminal


class SerialDiscoveryChecks(unittest.TestCase):
    def test_list_only_ch340_devices(self):
        ports = [SimpleNamespace(device=name, vid=vendor, pid=product)
                 for name, vendor, product in (
                     ("/dev/ttyUSB2", 0x1A86, 0x5523),
                     ("/dev/ttyUSB0", 0x1A86, 0x7523),
                     ("/dev/ttyUSB1", 0x0403, 0x6001),
                     ("/dev/ttyS0", None, None),
                 )]
        serial = (None, SimpleNamespace(comports=lambda: ports))
        with patch.object(terminal, "_pyserial", return_value=serial):
            self.assertEqual(terminal.devices(), ["/dev/ttyUSB0", "/dev/ttyUSB2"])

    def test_auto_requires_exactly_one_port(self):
        with patch.dict(os.environ, {"PORT": "auto"}), \
                patch.object(terminal, "_pyserial", return_value=(None, None)):
            for ports in ([], ["/dev/ttyUSB0", "/dev/ttyUSB1"]):
                with self.subTest(ports=ports), patch.object(terminal, "devices", return_value=ports):
                    with self.assertRaisesRegex(ValueError, "Expected one CH340 serial port"):
                        terminal.monitor()

    def test_missing_pyserial_names_dependency(self):
        with patch.dict(sys.modules, {"serial": None}):
            with self.assertRaisesRegex(ValueError, "Install pyserial"):
                terminal.devices()


@unittest.skipUnless(find_spec("serial"), "pyserial is required for pseudo-terminal checks")
class MonitorChecks(unittest.TestCase):
    def setUp(self):
        self.console, self.console_slave = pty.openpty()
        self.uart, self.uart_slave = pty.openpty()
        for fd in (self.console, self.console_slave, self.uart, self.uart_slave):
            self.addCleanup(os.close, fd)
        self.settings = termios.tcgetattr(self.console_slave)

    def launch(self, code, *, pass_fds=(), baud=""):
        child = subprocess.Popen(
            [sys.executable, "-c", "from tools.flow.terminal import monitor\n" + code],
            stdin=self.console_slave, stdout=self.console_slave, stderr=self.console_slave,
            env={**os.environ, "PORT": os.ttyname(self.uart_slave), "BAUD": baud},
            pass_fds=pass_fds,
        )
        self.addCleanup(self.reap, child)
        return child

    @staticmethod
    def reap(child):
        if child.poll() is None:
            child.kill()
            child.wait()

    def read_until(self, fd, expected):
        deadline = monotonic() + 3
        captured = bytearray()
        while expected not in captured:
            ready, _, _ = select([fd], [], [], max(0, deadline - monotonic()))
            if not ready:
                self.fail(f"expected {len(expected)} bytes, got {len(captured)} bytes "
                          f"ending with {bytes(captured[-80:])!r}")
            captured.extend(os.read(fd, 4096))
        return bytes(captured)

    def test_monitor_relay_and_exit(self):
        import serial

        child = self.launch("monitor()", baud="57600")
        self.read_until(self.console, b"at 57600 baud")
        with self.assertRaises(serial.SerialException):
            with serial.Serial(os.ttyname(self.uart_slave), exclusive=True):
                self.fail("monitor failed to lock the serial port")
        self.assertFalse(select([self.uart], [], [], 0.05)[0])

        payload = b"\x1b[2Juart output\r\n\xff"
        os.write(self.uart, payload)
        self.read_until(self.console, payload)

        os.write(self.console, b"A\x03\r")
        self.assertEqual(self.read_until(self.uart, b"A\x03\r"), b"A\x03\r")
        self.assertFalse(select([self.console], [], [], 0.05)[0])
        os.write(self.console, b"\x1d")
        self.assertEqual(child.wait(timeout=3), 0)
        self.assertFalse(select([self.uart], [], [], 0.05)[0])
        self.assertEqual(termios.tcgetattr(self.console_slave), self.settings)

    def test_start_callback_keeps_early_uart_output(self):
        payload = b"\x1b[32mfirst boot bytes\x1b[0m\r\n"
        # Fill more than a PTY's input queue before the launch returns.
        repeat = 2048
        child = self.launch(
            "import os\n"
            "def start():\n"
            "    print('upload log', flush=True)\n"
            f"    os.write({self.uart}, {payload!r} * {repeat})\n"
            "monitor(start)\n",
            pass_fds=(self.uart,),
        )
        output = self.read_until(self.console, payload * repeat)
        self.assertIn(b"at 115200 baud", output)
        self.assertEqual(output.count(b"upload log"), 1)
        os.write(self.console, b"\x1d")
        self.assertEqual(child.wait(timeout=3), 0)
        self.assertEqual(termios.tcgetattr(self.console_slave), self.settings)


if __name__ == "__main__":
    unittest.main()
