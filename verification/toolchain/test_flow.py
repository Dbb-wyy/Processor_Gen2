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

from tools.flow import cli, environment, fpga, xsim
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
        plan = list(cli.expand("test", self.suites))
        self.assertEqual(len(plan), len(set(plan)))
        self.assertTrue(set(plan).isdisjoint({"upload", "flash-sd", "program", "clean", "generate"}))
        self.assertTrue({"test-muldiv", "test-tap", "test-dual", "sim", "sim-bscan",
                         "sim-dtm", "test-firmware", "test-flash", "test-fs", "test-rtos",
                         "test-debug", "test-io", "test-io-soc", "test-sd",
                         "test-irq", "test-memory", "test-contract"}.issubset(plan))
        self.assertEqual({x[5:] for x in plan if x.startswith("core-")}, set(cli.cpu.CORES))

    def test_reject_bad_plan(self):
        for entries in ([], ["missing"], ["cycle"], ["program"], ["upload"], ["flash-sd"], ["clean"]):
            with self.subTest(entries=entries), self.assertRaises(ValueError):
                cli.execute("cycle", {"cycle": entries})

    def test_fail_fast(self):
        def fail():
            raise subprocess.CalledProcessError(9, "negative")

        with patch.object(cli, "BUILD", self.out), patch.dict(cli.TASKS, {"bad": fail}):
            with redirect_stdout(StringIO()), self.assertRaises(subprocess.CalledProcessError):
                cli.execute("suite", {"suite": ["bad", "test-map"]})
        data = json.loads((self.out / "reports/suite.json").read_text())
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
        cache = self.out / "m09/obj"
        cache.mkdir(parents=True)
        (cache / "Vtop__verFiles.dat").touch()
        image = self.out / "m09/loader.bit"
        image.touch()
        with patch.object(environment, "BUILD", self.out), redirect_stdout(StringIO()):
            environment.clean()
        self.assertTrue(image.exists())
        self.assertFalse(cache.exists())

    def test_program_requires_one_fresh_bitstream(self):
        with patch.object(fpga, "vivado") as launch, patch.object(fpga, "py"), \
                patch.object(fpga, "BUILD", self.out):
            for value in ("both", "bad", "1", "0"):
                with patch.dict(os.environ, DEBUG=value), self.assertRaises(ValueError):
                    fpga.program()
            launch.assert_not_called()

    def test_program_rejects_stale_image(self):
        board = self.out / "m11/board0"
        board.mkdir(parents=True)
        bit = board / "davinci_soc.bit"
        bit.touch()
        os.utime(bit, (1, 1))
        (board / "routed.dcp").touch()
        with patch.object(fpga, "vivado") as launch, patch.object(fpga, "py"), \
                patch.object(fpga, "BUILD", self.out), patch.dict(os.environ, DEBUG="0"):
            with self.assertRaisesRegex(ValueError, "stale bitstream"):
                fpga.program()
            launch.assert_not_called()

    def test_compile_only_is_not_a_simulation_pass(self):
        with patch.object(cli, "BUILD", self.out), patch.dict(os.environ, COMPILE_ONLY="1"), \
                patch.dict(cli.TASKS, {"sim": lambda: None}), redirect_stdout(StringIO()):
            with self.assertRaises(ValueError):
                cli.execute("test", {"test": ["sim"]})
            cli.execute("sim", {})
        data = json.loads((self.out / "reports/sim.json").read_text())
        self.assertEqual(data["results"][0]["status"], "COMPILED")


if __name__ == "__main__":
    unittest.main()
