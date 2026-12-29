"""Maintenance for disposable outputs and immutable, local release snapshots."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

from .paths import ROOT, BUILD, ARTIFACTS, BACKUPS, FPGA, REPORTS, TMP, ISA, SHELL, app_directory

GROUPS = ("firmware", "fpga", "sim", "debug", "reports", "logs", "tmp")


def check_tree(root):
    """Never traverse links, mount points or special files during clean-up."""
    if root.resolve() != root or root.is_mount():
        raise ValueError(f"unsafe directory: {root}")
    if not root.exists():
        return
    if not root.is_dir():
        raise ValueError(f"expected directory: {root}")
    for path in root.rglob("*"):
        if path.is_symlink() or (path.is_dir() and path.is_mount()) or not (
                path.is_file() or path.is_dir()):
            raise ValueError(f"unsafe entry: {path}")


def verilator_cache(folder):
    # Unknown files (including saved logs, waveforms and firmware) veto deletion.
    extensions = {".cpp", ".h", ".mk", ".dat", ".a", ".gch", ""}
    return all(p.is_file() and (p.suffix in {".o", ".d"} or
               (p.name.startswith(("V", "verilated")) and p.suffix in extensions))
               for p in folder.iterdir())


def caches(root):
    for path in (root / "sim/verilator").rglob("V*__verFiles.dat"):
        if path.is_file() and verilator_cache(path.parent):
            yield path.parent
    for path in (root / "sim/xsim").rglob("xsim.dir"):
        if path.is_dir() and not any(path.rglob("*.bit")):
            yield path
    if (root / "tmp").is_dir():
        yield root / "tmp"


def clean(root):
    check_tree(root)
    for directory in set(caches(root)):
        if directory.exists():
            print("Removing", directory)
            shutil.rmtree(directory)


def distclean():
    check_tree(BUILD)
    if not BUILD.exists():
        return
    unknown = [p.name for p in BUILD.iterdir() if p.name not in GROUPS or not p.is_dir()]
    if unknown:
        raise ValueError(f"unexpected build entries, inspect before removal: {unknown}")
    shutil.rmtree(BUILD)
    print("Removed", BUILD)


def disk_bytes(path):
    if not path.exists() or path.is_symlink():
        return 0
    return sum(p.stat().st_blocks * 512 for p in path.rglob("*")
               if not p.is_symlink() and p.is_file())


def size():
    check_tree(BUILD)
    def show(label, n):
        print(f"{label:24} {n / 1048576:10.2f} MiB")
    for name in GROUPS:
        show(name, disk_bytes(BUILD / name))
    show("Build total", disk_bytes(BUILD))
    show("Cleanable cache", sum(disk_bytes(p) for p in set(caches(BUILD))))
    show("Protected artifacts", disk_bytes(ARTIFACTS))
    show("Protected backups", disk_bytes(BACKUPS))


def sha256(path):
    with path.open("rb") as stream:
        h = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def source_digest():
    """Bind an offline regression to local sources, including untracked inputs."""
    digest = hashlib.sha256()
    inputs = [ROOT / "Makefile"]
    for folder in ("rtl", "software", "verification", "tools", "config"):
        inputs.extend(p for p in (ROOT / folder).rglob("*")
                      if p.is_file() and "__pycache__" not in p.parts and p.suffix != ".pyc")
    for path in sorted(inputs):
        digest.update(os.fsencode(path.relative_to(ROOT)) + b"\0")
        digest.update(bytes.fromhex(sha256(path)))
    return digest.hexdigest()


def snapshot(destination, files, metadata):
    """Copy a bounded inventory to a new release and verify before publishing."""
    if destination.resolve() != destination or destination.exists():
        raise ValueError(f"unsafe or existing release: {destination}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as stage:
        base = Path(stage)
        sums, sources = [], {}
        for name, source in sorted(files.items()):
            if Path(name).is_absolute() or ".." in Path(name).parts:
                raise ValueError(f"unsafe release entry: {name}")
            if source.resolve() != source or not source.is_file() or not source.stat().st_size:
                raise ValueError(f"missing or unsafe release input: {source}")
            out = base / name
            out.parent.mkdir(parents=True, exist_ok=True)
            digest = sha256(source)
            shutil.copy2(source, out)
            if sha256(out) != digest:
                raise ValueError(f"copy verification failed: {source}")
            sources[name] = ("generated from fpga/davinci_soc.bit by tools/flow/package.tcl"
                             if source.is_relative_to(TMP) else str(source.relative_to(ROOT)))
            sums.append(f"{digest}  {name}\n")
        manifest = base / "manifest.json"
        manifest.write_text(json.dumps(dict(metadata, sources=sources), indent=2) + "\n")
        sums.append(f"{sha256(manifest)}  manifest.json\n")
        (base / "SHA256SUMS").write_text("".join(sums))
        base.rename(destination)
    print("Archived", destination)


def validate_packet(path):
    from ..boot.upload import BASE, packet
    data = path.read_bytes()
    if data != packet(data[16:], BASE + int.from_bytes(data[8:12], "little")):
        raise ValueError(f"invalid G2U1 packet: {path}")


def archive():
    import yaml
    from .cli import expand
    from .fpga import check_bitstream_freshness
    from .workbench import app_name
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()
    commit = git("rev-parse", "HEAD")
    tags = git("tag", "--points-at", "HEAD").splitlines()
    version = os.getenv("VERSION") or (tags[0] if len(tags) == 1 else commit[:12])
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", version):
        raise ValueError("invalid VERSION")
    destination = ARTIFACTS / "releases" / version
    if destination.exists():
        raise ValueError(f"release already exists: {destination}")
    if git("tag", "--list", version) and version not in tags:
        raise ValueError("VERSION points at another commit")
    dirty = bool(git("status", "--porcelain"))
    if dirty and version in tags:
        raise ValueError("dirty checkout cannot be published as a Git tag")
    if os.getenv("ISA", ISA) != ISA or os.getenv("DEBUG", "1") != "1":
        raise ValueError("archive requires the standard ISA and DEBUG=1")
    if destination.resolve() != destination or TMP.resolve() != TMP:
        raise ValueError("unsafe staging or release directory")
    app = app_name()
    board = FPGA / "standard"
    subprocess.run([sys.executable, ROOT / "tools/check_jtag.py"], check=True)
    check_bitstream_freshness(board, "1")
    subprocess.run([sys.executable, ROOT / "tools/board/check_reports.py", board, "1"], check=True)
    report = REPORTS / "regression/test.json"
    record = json.loads(report.read_text())
    fingerprint = source_digest()
    if record.get("source_sha256") != fingerprint:
        raise ValueError("sources changed or unrecorded; run make test again")
    expected = list(expand("test", yaml.safe_load((ROOT / "config/flow.yaml").read_text())["suites"]))
    if record.get("plan") != expected or [(row["task"], row["status"]) for row in record["results"]] != [
            (name, "PASS") for name in expected]:
        raise ValueError("archive requires a complete passing make test report")
    files = {"fpga/davinci_soc.bit": board / "davinci_soc.bit",
             "fpga/boot.mem": board / "boot.mem",
             "firmware/BOOT.BIN": SHELL / "BOOT.BIN",
             "firmware/APP.BIN": app_directory(app, ISA) / "APP.BIN",
             "reports/regression.json": report}
    for image, binary in (("APP.BIN", app_directory(app, ISA) / "image.bin"),
                          ("BOOT.BIN", SHELL / "shell" / ISA / "app/image.bin")):
        frame = files["firmware/" + image]
        validate_packet(frame)
        if frame.read_bytes()[16:] != binary.read_bytes():
            raise ValueError(f"packet does not match its build: {frame}")
    for path in board.glob("*.rpt"):
        files["reports/" + path.name] = path
    compiler = subprocess.check_output([os.environ["CROSS_COMPILE"] + "gcc", "--version"],
                                       text=True).splitlines()[0]
    vivado = next(line.split(":", 1)[1].strip() for line in (board / "timing.rpt").read_text().splitlines()
                  if "Tool Version" in line)
    metadata = dict(version=version, commit=commit, tags=tags,
                    dirty=dirty, source_sha256=fingerprint, app=app, isa=ISA, debug=1,
                    device="xc7a35tfgg484-2", clock_hz=100000000, passed=len(expected),
                    gcc=compiler, vivado=vivado)
    TMP.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=TMP) as d:
        stage = Path(d)
        shutil.copyfile(files["fpga/davinci_soc.bit"], stage / "davinci_soc.bit")
        subprocess.run(["vivado", "-mode", "batch", "-source", ROOT / "tools/flow/package.tcl"],
                       cwd=stage, check=True)
        files["fpga/standard.mcs"] = stage / "standard.mcs"
        files["fpga/standard.prm"] = stage / "standard.prm"
        snapshot(destination, files, metadata)
