"""Check the public Make contract without opening any physical devices."""
from contextlib import redirect_stdout
from io import StringIO
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools.boot import jtag
from tools.boot.upload import BASE, LIMIT, packet
from tools.flow import cli, workbench as host
from tools.flow import paths


class Workbench(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.local = root/".gen2.local"
        self.image = root/"app.bin"
        self.frame = packet(b"\x01\x00\x01\x00\x00", BASE+2)
        self.image.write_bytes(self.frame)
        for ctx in [patch.object(host, "LOCAL", self.local), patch.dict(os.environ, {}, clear=True),
                    redirect_stdout(StringIO())]:
            ctx.__enter__()
            self.addCleanup(ctx.__exit__, None, None, None)

    def test_no_guess_and_explicit_override(self):
        with self.assertRaises(ValueError):
            host.app_name()
        self.local.write_text("PORT=/dev/custom\n")
        with patch.dict(os.environ, APP="interactive"):
            host.select()
        with patch.dict(os.environ, APP="hello", PORT="/dev/tmp"):
            host.preferences()
            self.assertEqual(host.app_name(), "hello")
            self.assertEqual(os.environ["PORT"], "/dev/tmp")
        self.assertEqual(host.app_name(), "interactive")
        self.assertEqual(host.local()["PORT"], "/dev/custom")
        for bad in ["", "no_such_example", "../interactive"]:
            with patch.dict(os.environ, APP=bad), self.assertRaises(ValueError):
                host.select()
        self.assertEqual(host.app_name(), "interactive")
        with self.assertRaises(ValueError):
            host.select()

    def test_local_is_data(self):
        self.local.write_text("APP=../../bad\n")
        with self.assertRaises(ValueError):
            host.app_name()
        self.local.write_text("IMAGE=other.bin\n")
        with self.assertRaises(ValueError):
            host.preferences()

    def test_ram_and_dev_do_not_deploy(self):
        with patch.dict(os.environ, IMAGE=str(self.image)), patch.object(jtag, "start") as start, \
                patch.object(host.jtag_sd, "install") as sd, patch.object(host.terminal, "monitor") as monitor:
            cli.TASKS["run"]()
            start.assert_called_once_with(self.frame, None)
            monitor.assert_not_called()
            start.reset_mock()
            cli.TASKS["dev"]()
            start.assert_not_called()
            monitor.call_args.args[0]()
            start.assert_called_once_with(self.frame, None)
            sd.assert_not_called()
            with self.assertRaises(ValueError):
                cli.TASKS["debug"]()
            with patch.dict(os.environ, APP="hello"), self.assertRaises(ValueError):
                cli.TASKS["flash-sd"]()
            sd.assert_not_called()
            cli.TASKS["flash-sd"]()
            sd.assert_called_once_with(self.frame, run=False)

    def test_shell_target_only(self):
        from tools.flow import soc
        path = self.image.parent/"shell"
        path.mkdir()
        (path/"BOOT.BIN").write_bytes(self.frame)
        with patch.object(host, "SHELL", path), patch.object(soc, "shell_images") as build, \
                patch.object(host.jtag_sd, "install") as sd:
            with patch.dict(os.environ, IMAGE=str(self.image)), self.assertRaises(ValueError):
                host.flash_shell()
            build.assert_not_called()
            host.flash_shell()
            sd.assert_called_once_with(self.frame, shell=True)

    def test_application_outputs_are_isolated_by_isa(self):
        root = self.image.parent
        firmware = root / "firmware"
        with patch.multiple(host, ROOT=root, LOGS=root / "logs"), \
                patch.object(paths, "FIRMWARE", firmware), patch.dict(os.environ, APP="hello"):
            for isa, relative in ((paths.ISA, "apps/hello"), ("rv32i", "apps/rv32i/hello")):
                with self.subTest(isa=isa), patch.dict(os.environ, ISA=isa):
                    out = firmware / relative
                    out.mkdir(parents=True)
                    (out / "image.bin").write_bytes(self.frame[16:])
                    with patch.object(host, "run") as compile_app:
                        self.assertEqual(host.build(), out)
                        self.assertEqual((out / "APP.BIN").read_bytes(), packet(self.frame[16:]))
                        self.assertEqual(compile_app.call_args.kwargs["log"], root / "logs/app-build.log")

    def test_all_host_targets_excluded_from_suites(self):
        for name in cli.HOST:
            with self.subTest(name=name), self.assertRaises(ValueError):
                cli.execute("test-only", {"test-only": [name]})
        self.assertFalse({"firmware", "bitstream", "images-shell"} & cli.TASKS.keys())

    def test_ram_entry_alignment_and_bounds(self):
        folder = self.image.parent
        with patch.object(jtag, "ROOT", folder):
            for debug in (True, False):
                script = (folder / jtag.ram_script(folder, self.frame, debug)).read_text()
                self.assertIn("reg pc 0x10000002" if debug else "resume 0x10000002", script)
                self.assertIn("check_words", script)
                self.assertNotIn("reset", script)
                self.assertEqual((folder/"payload.bin").read_bytes(), self.frame[16:]+bytes(3))
            with self.assertRaises(ValueError):
                jtag.load_words(self.image, b"too large", BASE+LIMIT-4)

    def test_status_is_passive(self):
        with patch.object(jtag, "adapters", return_value=[]), \
                patch.object(host.terminal, "devices", return_value=[]), \
                patch("subprocess.run") as cmd:
            host.status()
            cmd.assert_not_called()
