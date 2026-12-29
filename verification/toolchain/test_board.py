"""Exercise board failure reporting and UART freshness without devices."""
from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import MagicMock, patch

from tools.boot import jtag
from tools.flow import board, cli


class ScriptedPort:
    """Supply byte streams only from memory, with an explicit request/reply order."""

    def __init__(self, exchanges=(), pending=b""):
        self.exchanges = list(exchanges)
        self.rx = bytearray(pending)

    @property
    def in_waiting(self):
        return len(self.rx)

    def read(self, size):
        data = bytes(self.rx[:size])
        del self.rx[:size]
        return data

    def write(self, data):
        request, reply = self.exchanges.pop(0)
        if request != data:
            raise AssertionError(f"unexpected request {data!r}, expected {request!r}")
        self.rx.extend(reply)
        return len(data)


class BoardChecks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name)
        for setting in (patch.object(board, "ACCEPTANCE", self.out),
                        patch.object(jtag, "adapters", side_effect=AssertionError("no USB discovery")),
                        patch.object(board.terminal, "_pyserial", side_effect=AssertionError("no serial access")),
                        patch.dict("os.environ", {"BOARD_TIMEOUT": "1", "BOARD_TRUST": ""}),
                        redirect_stdout(StringIO())):
            setting.__enter__()
            self.addCleanup(setting.__exit__, None, None, None)

    def report(self):
        path, = (self.out / "test-board").glob("run-*/report.json")
        return {row["item"]: row for row in json.loads(path.read_text())["results"]}

    def test_host_tasks_are_forbidden_in_offline_suites(self):
        for name in ("reset", "test-board"):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "side effect"):
                cli.execute("injected", {"injected": [name]})

    def test_fallback_fails_after_uart_is_open_and_keeps_bytes(self):
        target = board.Board("reset")
        serial = MagicMock()
        serial.__enter__.return_value = serial
        payload = b"G2R1 app FALLBACK UART\r\n"

        def capture(port, launch, received):
            serial.__enter__.assert_called_once()
            port.reset_input_buffer.assert_called_once()
            launch()
            received.extend(payload)

        with patch.object(board.terminal, "open_port", return_value=serial), \
                patch.object(board.terminal, "_capture_start", side_effect=capture), \
                patch.object(target, "jtag") as transport, \
                self.assertRaisesRegex(ValueError, "ROM rejected app"):
            target.reset("app", probe=True)
        transport.assert_called_once_with("app", ["gen2_reset 2", "shutdown"], b"GEN2 RESET RELEASED mode=2")
        serial.write.assert_not_called()
        self.assertEqual((target.path / "app.uart.bin").read_bytes(), payload)

    def test_identity_failure_blocks_board_actions(self):
        with patch.object(board.Board, "identify", side_effect=ValueError("bad signature")), \
                patch.object(board.Board, "reset") as reset, \
                self.assertRaisesRegex(ValueError, "Board test failed"):
            board.test_board()
        reset.assert_not_called()
        report = self.report()
        self.assertEqual(report["identity"]["detail"], "bad signature")
        self.assertEqual(report["uart"]["status"], "BLOCKED")
        self.assertEqual(report["native-jtag"]["status"], "MANUAL")

    def test_default_run_proves_loader_only(self):
        port = ScriptedPort([(b"G2U1", b"H"), (bytes(12), b"E")])
        port.reset_input_buffer = MagicMock()
        context = MagicMock()
        context.__enter__.return_value = port

        def capture(serial, launch, received):
            self.assertIs(serial, port)
            serial.reset_input_buffer.assert_called_once()
            launch()
            received.extend(b"G2R1 uart OK\r\n")

        with patch.object(board.terminal, "open_port", return_value=context), \
                patch.object(board.terminal, "_capture_start", side_effect=capture), \
                patch.object(board.Board, "jtag") as transport, \
                patch.object(board.Board, "ram", side_effect=AssertionError("unexpected RAM load")):
            board.test_board()
        self.assertEqual([c.args[0] for c in transport.call_args_list], ["identity", "uart"])
        self.assertEqual(port.exchanges, [])
        path, = (self.out / "test-board").glob("run-*/report.json")
        data = json.loads(path.read_text())
        self.assertEqual(data["status"], "PASS")
        self.assertIsNone(data["active"])
        rows = self.report()
        self.assertEqual({name for name, row in rows.items() if row["status"] == "PASS"},
                         {"identity", "uart"})
        for name in ("shell", "app", "flash", "ram", "user-io", "sd-detect", "power-cycle"):
            self.assertEqual(rows[name]["status"], "MANUAL")
        self.assertEqual((path.parent / "uart.uart.bin").read_bytes(), b"G2R1 uart OK\r\nHE")

    def test_interruption_never_leaves_an_apparent_pass(self):
        with patch.object(board.Board, "identify", return_value=None), \
                patch.object(board.Board, "reset", side_effect=KeyboardInterrupt), \
                self.assertRaises(KeyboardInterrupt):
            board.test_board()
        path, = (self.out / "test-board").glob("run-*/report.json")
        data = json.loads(path.read_text())
        self.assertEqual(data["status"], "RUNNING")
        self.assertEqual(data["active"], "uart")
        self.assertEqual(data["results"][0]["item"], "identity")

    def test_invalid_selection_stops_before_any_transport(self):
        with patch.object(board.Board, "jtag") as transport, \
                patch.object(board.terminal, "open_port") as serial:
            for key, value, action in (("BOARD_TRUST", "shell,unknown", board.test_board),
                                       ("MODE", "other", board.reset),
                                       ("BOARD_TIMEOUT", "0", board.test_board)):
                with self.subTest(key=key), patch.dict("os.environ", {key: value}), \
                        self.assertRaises(ValueError):
                    action()
            transport.assert_not_called()
            serial.assert_not_called()

    def test_one_uart_recovery_and_independent_checks_continue(self):
        def reset(mode, name=None, probe=False):
            self.assertTrue(probe)
            if name is None and mode in ("uart", "shell"):
                raise ValueError(f"initial {mode} failure")
            return "confirmed"

        with patch.dict("os.environ", {"BOARD_TRUST": "shell,flash,ram"}), \
                patch.object(board.Board, "identify", return_value=None), \
                patch.object(board.Board, "reset", side_effect=reset) as launch, \
                patch.object(board.Board, "ram", return_value="RAM passed"), \
                self.assertRaisesRegex(ValueError, "Board test failed"):
            board.test_board()
        report = self.report()
        self.assertEqual(report["uart"]["detail"], "initial uart failure")
        self.assertEqual(report["shell"]["detail"], "initial shell failure")
        self.assertEqual(report["recovery"]["status"], "PASS")
        path, = (self.out / "test-board").glob("run-*/report.json")
        self.assertEqual(json.loads(path.read_text())["status"], "FAIL")
        self.assertEqual(report["flash"]["status"], "PASS")
        self.assertEqual(report["ram"]["status"], "PASS")
        self.assertEqual(report["app"]["status"], "MANUAL")
        self.assertEqual(launch.call_count, 4)
        launch.assert_any_call("uart", name="recovery", probe=True)

    def test_openocd_timeout_keeps_partial_log(self):
        log = self.out / "openocd.log"
        timeout = subprocess.TimeoutExpired("openocd", 1, output=b"partial\n")
        with patch.object(jtag, "adapters", return_value=["target"]), \
                patch.object(jtag.subprocess, "run", side_effect=timeout), \
                self.assertRaisesRegex(ValueError, "OpenOCD timed out"):
            jtag.execute("reset", "config/openocd/boot-reset.cfg", timeout=1, log=log)
        self.assertEqual(log.read_bytes(), b"partial\n")

    def test_uart_timeout_after_wrong_response_keeps_bytes(self):
        port = MagicMock()
        port.in_waiting = 10
        port.read.return_value = b"wrong data"
        uart = board.UART(port, 1)
        with patch.object(board, "monotonic", side_effect=[0, 0, 1]), \
                self.assertRaisesRegex(ValueError, "UART timeout"):
            uart.expect(b"G2R1 uart OK\r\n")
        self.assertEqual(uart.data, b"wrong data")

    def test_scripted_live_probes(self):
        for mode, banner, exchanges in (
            ("uart", b"", [(b"G2U1", b"H"), (bytes(12), b"E")]),
            ("shell", b"rv:/> ", [(b"pwd\r", b"pwd\r\n/\r\nrv:/> ")]),
            ("app", b"GEN2 UART | help | Ctrl+C: shell\r\napp> ",
             [(b"upper gen2\r", b"upper gen2\r\nGEN2\r\napp> ")]),
            ("flash", b"GEN2 FLASH BOOT PASS\r\n", []),
        ):
            with self.subTest(mode=mode):
                port = ScriptedPort(exchanges)
                uart = board.UART(port, 1)
                uart.data.extend(banner)
                board.Board.probe(mode, uart)
                self.assertEqual(port.exchanges, [])
                self.assertEqual(uart.data, banner + b"".join(rx for _, rx in exchanges))

    def test_stale_replies_never_pass(self):
        for mode, banner, request, stale in (
            ("uart", b"", b"G2U1", b"HELLO"),
            ("shell", b"rv:/> ", b"pwd\r", b"pwd\r\n/\r\nrv:/> "),
            ("app", b"GEN2 UART | help | Ctrl+C: shell\r\napp> ",
             b"upper gen2\r", b"upper gen2\r\nGEN2\r\napp> "),
        ):
            for queued in (False, True):
                with self.subTest(mode=mode, queued=queued):
                    port = ScriptedPort([(request, b"")], stale if queued else b"")
                    uart = board.UART(port, 1)
                    uart.data.extend(banner if queued else banner + stale)
                    with patch.object(board, "monotonic", side_effect=range(8)), \
                            self.assertRaisesRegex(ValueError, "UART timeout"):
                        board.Board.probe(mode, uart)
                    self.assertEqual(uart.data, banner + stale)
                    self.assertEqual(port.exchanges, [])

    def test_loader_rejects_text_containing_acknowledgements(self):
        for wrong in (b"HELLO", b"noiseH", b"HE"):
            with self.subTest(wrong=wrong):
                uart = board.UART(ScriptedPort([(b"G2U1", wrong)]), 1)
                with self.assertRaisesRegex(ValueError, "Unexpected UART response"):
                    board.Board.probe("uart", uart)
                self.assertEqual(uart.data, wrong)

    def test_shell_first_error_is_not_masked_by_a_later_success(self):
        replies = b"pwd\r\nERR\r\nrv:/> pwd\r\n/\r\nrv:/> "
        uart = board.UART(ScriptedPort([(b"pwd\r", replies)]), 1)
        uart.data.extend(b"rv:/> ")
        with self.assertRaisesRegex(ValueError, "Shell reported ERR"):
            board.Board.probe("shell", uart)
        self.assertTrue(uart.data.endswith(replies))

    def test_split_marker_after_noise_and_previous_match(self):
        port = MagicMock()
        port.in_waiting = 20
        port.read.side_effect = [b"noiseG2", b"R1 uart O", b"K\r\nX", b"Y"]
        uart = board.UART(port, 1)
        uart.expect(b"G2R1 uart OK\r\n", b"G2R1 uart FALLBACK UART\r\n")
        self.assertEqual(uart.expect(b"XY"), b"XY")

    def test_ram_needs_a_new_signature_after_launch(self):
        target = board.Board("test-board")
        (self.out / "image.bin").write_bytes(b"\x01\x00")
        signature = b"GEN2 RV32I C PASS 43\r\n"
        context = MagicMock()
        port = context.__enter__.return_value
        port.in_waiting = 0

        def capture(serial, launch, received):
            launch()
            received.extend(signature)

        with patch.object(board, "firmware", return_value=self.out), \
                patch.object(jtag, "ram_script", return_value="mock.cfg"), \
                patch.object(target, "jtag"), \
                patch.object(board.terminal, "open_port", return_value=context), \
                patch.object(board.terminal, "_capture_start", side_effect=capture):
            with patch.object(board, "monotonic", side_effect=[0, 1]), \
                    self.assertRaisesRegex(ValueError, "UART timeout"):
                target.ram()
            port.read.return_value = signature
            self.assertIn("RAM readback", target.ram())
            self.assertEqual((target.path / "ram.uart.bin").read_bytes(), signature * 2)

    def test_recovery_failure_does_not_replace_the_initial_error(self):
        responses = [ValueError("OpenOCD timed out"), ValueError("UART timeout"), "Flash passed"]
        with patch.dict("os.environ", {"BOARD_TRUST": "flash"}), \
                patch.object(board.Board, "identify", return_value=None), \
                patch.object(board.Board, "reset", side_effect=responses) as launch, \
                self.assertRaisesRegex(ValueError, "Board test failed"):
            board.test_board()
        report = self.report()
        self.assertEqual(report["uart"]["detail"], "OpenOCD timed out")
        self.assertEqual(report["recovery"]["detail"], "UART timeout")
        self.assertEqual(report["flash"]["status"], "PASS")
        self.assertEqual(launch.call_count, 3)

    @unittest.skipUnless(shutil.which("tclsh"), "needs a local Tcl interpreter")
    def test_tcl_clears_pending_and_restores_poll_after_errors(self):
        completed = subprocess.run(["tclsh", "verification/toolchain/reset_mock.tcl"],
                                   cwd=board.ROOT, capture_output=True, text=True, timeout=5)
        self.assertEqual(completed.returncode, 0, completed.stdout + completed.stderr)
        self.assertIn("PASS boot reset Tcl fault injection", completed.stdout)
