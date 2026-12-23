"""Validate Vivado 2025.2.1 English reports for the Davinci SoC."""
from pathlib import Path
import re
import sys


def check(folder, debug):
    def read(name):
        return (folder / (name + ".rpt")).read_text()

    def require(condition, message):
        if not condition:
            raise SystemExit(f"{folder}: {message}")

    routing = read("route")
    def count(key):
        match = re.search(r"# of " + key + r"\.+\s*:\s*(\d+)", routing)
        require(match, "missing routing count " + key)
        return int(match[1])

    require(count("routable nets") == count("fully routed nets") > 0
            and count("nets with routing errors") == 0, "routing incomplete")
    timing = read("timing")
    checks = dict(re.findall(r"checking (\w+) \((\d+)\)", timing))
    require(len(checks) >= 12, "incomplete check_timing")
    for key, value in checks.items():
        require(int(value) == (7 if key == "no_input_delay" else 0),
                f"review check_timing {key} ({value})")
    # Asynchronous button, card detect and open-drain / serial inputs.
    ports = timing.split("checking no_input_delay (7)")[-1].split("6. checking")[0]
    require(set(re.findall(r"^[\w\[\]]+$", ports, re.M)) ==
            {"sys_rst_n", "key[0]", "key[1]", "uart_rxd", "sd_cd", "iic_scl", "iic_sda"},
            "unexpected inputs without delay")
    cdc = read("cdc")
    rows = re.findall(r"^(CDC-\d+)\s+(\w+)\s+(\d+)\s+", cdc, re.M)
    # report_cdc may omit the four input-only ports. Check all six in
    # the post-route netlist independently of the CDC summary.
    pairs = read("synchronizers").splitlines()
    require(len(pairs) == 6 and {p.split()[1] for p in pairs if p.startswith("PASS ")} ==
            {"uart_rxd", "iic_scl", "iic_sda", "key[0]", "key[1]", "sd_cd"},
            "missing synchronized input")
    inputs = sum("CDC-3" in line and "False Path" in line for line in cdc.splitlines())
    require(inputs in (2, 6), "review input CDCs")
    expected = {("CDC-3", "Info", str(inputs + 2 * debug)), ("CDC-9", "Info", "1")}
    if debug:
        expected.add(("CDC-6", "Warning", "2"))
        for name in ("req_mailbox_reg", "reply_hold_reg"):
            require(any("CDC-6" in line and "Max Delay Datapath Only" in line
                        and name in line for line in cdc.splitlines()), "review " + name)
    require(set(rows) == expected, f"review CDC {rows}")
    drc = read("drc")
    require("Checks found:" in drc, "missing DRC summary")
    for rule in re.findall(r"^\| (\S+-\d+)\s+\|", drc, re.M):
        require(rule in ("DPOP-1", "DPOP-2", "RPBF-3"), "review DRC " + rule)
    pins = re.findall(r"^Device port (\S+) expects", drc, re.M)
    require(all(pin in {"flash_dq[1]", "flash_dq[2]", "flash_dq[3]"} for pin in pins),
            f"review port buffers {pins}")
    header = re.search(r"^\s*WNS\(ns\).*WPWS\(ns\).*\n.*\n([^\n]+)", timing, re.M)
    require(header, "missing timing summary")
    fields = header[1].split()
    require(len(fields) == 12, "unexpected slack report format")
    for i, name in enumerate(("setup", "hold", "pulse width")):
        slack, total, failures, endpoints = map(float, fields[i*4:i*4+4])
        require(slack >= 0 and total == failures == 0 and endpoints > 0,
                f"{name} slack {slack} ns, {failures} failures")
    print(f"PASS {folder} routing, constraints, CDC, DRC, setup, hold and pulse width")


if __name__ == "__main__":
    check(Path(sys.argv[1]), int(sys.argv[2]))
