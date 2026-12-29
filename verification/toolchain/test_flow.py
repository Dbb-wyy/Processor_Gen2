"""Exercise orchestration and failure paths without any FPGA or subprocess simulation."""
from contextlib import redirect_stdout
from io import StringIO
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import yaml

from tools.flow import cli, environment, fpga, paths, xsim
from tools.flow.common import ROOT


class FlowChecks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name) / "build"
        self.out.mkdir()
        self.suites = yaml.safe_load((ROOT / "config/flow.yaml").read_text())["suites"]

    def test_targets(self):
        listed = set(subprocess.check_output(["make", "--no-print-directory", "list"], text=True).split())
        public = {name for name in cli.TASKS if not name.startswith("core-")}
        self.assertEqual(listed, public | self.suites.keys())
        for name in listed:
            self.assertTrue(list(cli.expand(name, self.suites)))

    def test_coverage(self):
        for name in ("test-offline", "test"):
            with self.subTest(suite=name):
                plan = list(cli.expand(name, self.suites))
                self.assertEqual(len(plan), len(set(plan)))
                self.assertIn("test-tools", plan)
                excluded = cli.HOST.keys() | cli.MAINTENANCE.keys() | {"program", "generate"}
                self.assertTrue(set(plan).isdisjoint(excluded))
        plan = set(cli.expand("test", self.suites))
        self.assertTrue({"test-muldiv", "test-tap", "test-dual", "sim", "sim-bscan",
                         "sim-dtm", "test-firmware", "test-flash", "test-fs", "test-rtos",
                         "test-debug", "test-io", "test-io-soc", "test-sd",
                         "test-irq", "test-memory", "test-contract"}.issubset(plan))
        self.assertEqual({x[5:] for x in plan if x.startswith("core-")}, set(cli.cpu.CORES))

    def test_reject_bad_plan(self):
        for entries in ([], ["missing"], ["cycle"], ["program"], ["upload"], ["flash-sd"],
                        *([name] for name in cli.MAINTENANCE)):
            with self.subTest(entries=entries), self.assertRaises(ValueError):
                cli.execute("cycle", {"cycle": entries})

    def test_fail_fast(self):
        def fail():
            raise subprocess.CalledProcessError(9, "negative")

        with patch.object(cli, "BUILD", self.out), patch.dict(cli.TASKS, {"bad": fail}):
            with redirect_stdout(StringIO()), self.assertRaises(subprocess.CalledProcessError):
                cli.execute("suite", {"suite": ["bad", "test-map"]})
        data = json.loads((self.out / "reports/regression/suite.json").read_text())
        self.assertEqual(data["plan"], ["bad", "test-map"])
        self.assertEqual([x["status"] for x in data["results"]], ["FAIL"])

    def test_xsim_cannot_reuse_pass(self):
        log = self.out / "sim.log"
        log.write_text("PASS marker\n")
        def fake_run(*args, **kwargs):
            if args[0] == "xsim":
                self.assertFalse(log.exists())
                log.write_text("PASS marker\nFatal: injected\n")

        with patch.object(xsim, "run", fake_run), patch.dict(os.environ, COMPILE_ONLY="0"):
            with self.assertRaisesRegex(ValueError, "XSim reported"):
                xsim.snapshot(self.out, "tb", "sim", ["PASS marker"])

    def test_clean(self):
        cache = self.out / "sim/verilator/loader/obj"
        cache.mkdir(parents=True)
        (cache / "Vtop__verFiles.dat").touch()
        image = self.out / "fpga/legacy/boot/loader.bit"
        image.parent.mkdir(parents=True)
        image.touch()
        with patch.object(environment, "BUILD", self.out), redirect_stdout(StringIO()):
            environment.clean()
        self.assertTrue(image.exists())
        self.assertFalse(cache.exists())

    def test_program_requires_one_fresh_bitstream(self):
        with patch.object(fpga, "vivado") as launch, patch.object(fpga, "py"), \
                patch.object(paths, "FPGA", self.out):
            for value in ("both", "bad", "1", "0"):
                with patch.dict(os.environ, DEBUG=value), self.assertRaises(ValueError):
                    fpga.program()
            launch.assert_not_called()

    def test_program_rejects_stale_image(self):
        board = self.out / "experimental"
        board.mkdir(parents=True)
        bit = board / "davinci_soc.bit"
        bit.touch()
        os.utime(bit, (1, 1))
        (board / "routed.dcp").touch()
        with patch.object(fpga, "vivado") as launch, patch.object(fpga, "py"), \
                patch.object(paths, "FPGA", self.out), patch.dict(os.environ, DEBUG="0"):
            with self.assertRaisesRegex(ValueError, "stale bitstream"):
                fpga.program()
            launch.assert_not_called()

    def test_bitstream_freshness_tracks_local_boot_rom_inputs(self):
        root = self.out / "repo"
        board = self.out / "board"
        board.mkdir()
        for name in ("routed.dcp", "boot.mem", "synth.dcp", "davinci_soc.bit"):
            path = board / name
            path.touch()
            stamp = 2 if path.suffix == ".bit" else 1
            os.utime(path, (stamp, stamp))
        inputs = (
            "rtl/platform/davinci_soc.xdc", "config/soc.yaml",
            "software/boot/uart.c", "software/boot/sd_boot.c", "software/boot/boot.h",
            "software/runtime/start.S", "software/runtime/memory.c", "software/runtime/image.ld",
            "software/bsp/sd.c", "software/bsp/include/sd.h", "software/bsp/include/soc_map.h",
            "software/fs/disk.c", "software/rtos/include/string.h",
            "tools/software/firmware.py", "tools/software/fs_build.sh",
        )
        flash = "software/boot/flash_boot.c"
        apps = ("software/boot/sd_writer.c", "software/examples/interactive.c", "software/rtos/shell.c")
        for name in (*inputs, flash, *apps):
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.touch()
            stamp = 3 if name in apps else 1
            os.utime(path, (stamp, stamp))

        with patch.object(fpga, "ROOT", root):
            for name in inputs:
                with self.subTest(source=name):
                    path = root / name
                    os.utime(path, (3, 3))
                    for mode in ("0", "1"):
                        with self.assertRaisesRegex(ValueError, f"stale bitstream.*DEBUG={mode}"):
                            fpga.check_bitstream_freshness(board, mode)
                    os.utime(path, (1, 1))
            os.utime(root / flash, (3, 3))
            fpga.check_bitstream_freshness(board, "0")
            with self.assertRaisesRegex(ValueError, "stale bitstream.*DEBUG=1"):
                fpga.check_bitstream_freshness(board, "1")
            os.utime(root / flash, (1, 1))
            fpga.check_bitstream_freshness(board, "1")

    def test_compile_only_is_not_a_simulation_pass(self):
        with patch.object(cli, "BUILD", self.out), patch.dict(os.environ, COMPILE_ONLY="1"), \
                patch.dict(cli.TASKS, {"sim": lambda: None}), redirect_stdout(StringIO()):
            with self.assertRaises(ValueError):
                cli.execute("test", {"test": ["sim"]})
            cli.execute("sim", {})
        data = json.loads((self.out / "reports/regression/sim.json").read_text())
        self.assertEqual(data["results"][0]["status"], "COMPILED")


if __name__ == "__main__":
    unittest.main()
