"""Host prerequisites and cleanup limited to rebuildable simulator caches."""
import os
import shutil
from pathlib import Path
from .common import BUILD


def doctor():
    prefix = os.environ["CROSS_COMPILE"]
    tools = ["make", "cc", "c++", "verilator", "openocd", "gdb-multiarch", "mkfs.fat",
             "vivado", "xvlog", "xelab", "xsim", "timeout"]
    tools += [prefix + tool for tool in ("gcc", "objcopy", "objdump", "size", "readelf")]
    checks = {name: shutil.which(name) for name in tools}
    for key, files in {"FREERTOS_KERNEL": ["tasks.c", "list.c", "queue.c", "include/FreeRTOS.h"],
                       "XILFFS_SRC": ["ff.c", "include/ff.h"]}.items():
        folder = Path(os.environ[key])
        checks[key] = folder if all((folder / f).is_file() for f in files) else None
    for key, path in checks.items():
        print(f"{key:28} {path or 'MISSING'}")
    if not all(checks.values()):
        raise ValueError("missing full regression prerequisites; see tools/README.md")


def clean():
    # Delete only identifiable generated simulator directories. Keep firmware,
    # reports, SD images, DCPs and bitstreams, including the M09 recovery build.
    if BUILD.is_symlink():
        raise ValueError("refusing to clean a symlinked build directory")
    candidates = {p.parent for p in BUILD.rglob("V*__verFiles.dat")}
    candidates.update(p for p in BUILD.rglob("xsim.dir") if p.is_dir())
    for path in sorted(candidates, reverse=True):
        if (path == BUILD or path.resolve() != path or not path.is_dir()
                or path.name in ("reports", "m09") or any(path.rglob("*.bit"))):
            continue
        print("Removing simulator cache", path)
        shutil.rmtree(path)
