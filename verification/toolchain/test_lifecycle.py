"""Exercise cleanup and archives only inside disposable test fixtures."""
from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from tools.flow import cli, lifecycle as life


class LifecycleChecks(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.build = self.root / "build"
        self.release = self.root / "artifacts/releases/V1.0"
        self.backup = self.root / "backups/flash/original-a.bin"
        self.backup.parent.mkdir(parents=True)
        self.backup.write_bytes(b"irreplaceable")
        self.stdout = StringIO()
        for context in (patch.multiple(life, ROOT=self.root, BUILD=self.build,
                                       ARTIFACTS=self.root/"artifacts", BACKUPS=self.root/"backups"),
                        redirect_stdout(self.stdout)):
            context.__enter__()
            self.addCleanup(context.__exit__, None, None, None)

    def put(self, name):
        path = self.build / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(b"test")
        return path

    def test_clean_and_distclean_boundaries(self):
        keep = [self.put(p) for p in ("fpga/standard/soc.bit", "firmware/apps/demo/APP.BIN",
                                      "reports/regression/test.json", "sim/target/notes.log",
                                      "fpga/standard/Vtop__verFiles.dat")]
        discard = [self.put(p) for p in ("sim/verilator/core/obj/Vtop__verFiles.dat",
                                         "sim/xsim/board/xsim.dir/kernel", "tmp/trial.log")]
        life.snapshot(self.release, {"fpga/soc.bit": keep[0]}, {"version": "V1.0"})
        life.size()
        self.assertIn("Cleanable cache", self.stdout.getvalue())
        life.clean(self.build)
        self.assertTrue(all(p.exists() for p in keep))
        self.assertFalse(any(p.exists() for p in discard))
        life.distclean()
        life.distclean()
        self.assertFalse(self.build.exists())
        self.assertEqual((self.release/"fpga/soc.bit").read_bytes(), b"test")
        self.assertEqual(self.backup.read_bytes(), b"irreplaceable")

    def test_nested_link_fails_before_deleting_anything(self):
        cache = self.put("sim/verilator/test/obj/Vtop__verFiles.dat")
        (self.build/"tmp").symlink_to(self.backup.parent, target_is_directory=True)
        for command in (lambda: life.clean(self.build), life.distclean, life.size):
            with self.assertRaises(ValueError):
                command()
            self.assertTrue(cache.exists())
            self.assertTrue(self.backup.exists())

    def test_root_link_and_old_layout_are_not_cleaned(self):
        self.build.symlink_to(self.backup.parent, target_is_directory=True)
        with self.assertRaises(ValueError):
            life.distclean()
        self.build.unlink()
        old = self.put("m1315/flash/original-a.bin")
        with self.assertRaises(ValueError):
            life.distclean()
        self.assertTrue(old.exists())

    def test_archive_is_verified_and_never_overwritten(self):
        src = self.put("firmware/shell/BOOT.BIN")
        files = {"firmware/BOOT.BIN": src}
        life.snapshot(self.release, files, {"version": "V1.0"})
        manifest = json.loads((self.release/"manifest.json").read_text())
        self.assertEqual(manifest["sources"]["firmware/BOOT.BIN"], "build/firmware/shell/BOOT.BIN")
        for line in (self.release/"SHA256SUMS").read_text().splitlines():
            digest, name = line.split("  ")
            self.assertEqual(digest, life.sha256(self.release/name))
        src.write_bytes(b"replacement")
        with self.assertRaises(ValueError):
            life.snapshot(self.release, files, {})
        self.assertEqual((self.release/"firmware/BOOT.BIN").read_bytes(), b"test")

    def test_failed_archive_never_publishes_partial_output(self):
        src = self.put("firmware/shell/BOOT.BIN")
        for invalid in ({"a": src, "b": self.build/"missing"}, {"../escape": src}):
            with self.assertRaises(ValueError):
                life.snapshot(self.release, invalid, {})
            self.assertFalse(self.release.exists())
        self.assertFalse((self.release.parent/"escape").exists())

    def test_archive_rejects_corrupt_packets(self):
        from tools.boot.upload import packet
        path = self.put("firmware/shell/BOOT.BIN")
        data = packet(b"\x01\x00")
        path.write_bytes(data)
        life.validate_packet(path)
        for broken in (data[:-1], data[:-1] + b"x", b"bad!" + data[4:]):
            path.write_bytes(broken)
            with self.assertRaises(ValueError):
                life.validate_packet(path)

    def test_cache_names_elsewhere_are_preserved(self):
        paths = [self.put(name) for name in ("sim/data/xsim.dir/info",
                                              "sim/verilator/saved/Vfoo__verFiles.dat",
                                              "sim/verilator/saved/test.bit")]
        life.clean(self.build)
        self.assertTrue(all(p.exists() for p in paths))

    def test_preserve_verilator_folder_with_saved_evidence(self):
        self.put("sim/verilator/test/obj/Vtb__verFiles.dat")
        log = self.put("sim/verilator/test/obj/results.log")
        life.clean(self.build)
        self.assertTrue(log.is_file())

    def test_fingerprint_includes_new_sources_and_excludes_build(self):
        (self.root / "Makefile").write_text("all:")
        before = life.source_digest()
        self.put("logs/test.log")
        self.assertEqual(before, life.source_digest())
        (self.root / "rtl").mkdir()
        source = self.root / "rtl/new.sv"
        source.write_text("module top; endmodule")
        added = life.source_digest()
        self.assertNotEqual(before, added)
        source.write_text("module cpu; endmodule")
        self.assertNotEqual(added, life.source_digest())

    def test_maintenance_cannot_be_nested_in_suite(self):
        for name in cli.MAINTENANCE:
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "side effect"):
                cli.execute("injected", {"injected": [name]})
