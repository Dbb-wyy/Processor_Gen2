"""Build standalone boot or application images using the SoC address map."""
import argparse
import os
import re
from pathlib import Path
import subprocess
import sys
import yaml

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from tools.flow.paths import FIRMWARE, ROOT as root, app_directory

rt = root / "software/runtime"
parser = argparse.ArgumentParser()
parser.add_argument("mode", choices=("boot", "app", "jump"))
parser.add_argument("sources", nargs="*", type=Path)
parser.add_argument("--isa", choices=("rv32i","rv32im","rv32imc","rv32imc_zicsr_zifencei"), default="rv32i")
parser.add_argument("--app-name")
parser.add_argument("--output", type=Path)
parser.add_argument("-D", action="append", default=[], dest="defines")
parser.add_argument("-I", action="append", default=[], type=Path, dest="includes")
args = parser.parse_args()
regions = yaml.safe_load((root/"config/soc.yaml").read_text())["regions"]
boot = args.mode != "app"
code, data = ("BOOT_ROM","BOOT_RAM") if boot else ("MAIN_RAM","MAIN_RAM")
if args.app_name is not None and (args.mode != "app" or not re.fullmatch(r"[A-Za-z0-9_]+", args.app_name)):
    parser.error("--app-name requires an app and a simple name")
if args.output is not None:
    out = args.output.resolve() / args.isa / (args.app_name or args.mode)
elif args.app_name is not None:
    out = app_directory(args.app_name, args.isa)
else:
    group = FIRMWARE / ("boot" if boot else "tests")
    out = group / args.isa / args.mode
out.mkdir(parents=True,exist_ok=True)
lines = ["MEMORY {"]
for name in dict.fromkeys((code,data)):
    start, size = regions[name][:2]
    lines.append(f"  {name} : ORIGIN = {start}, LENGTH = {size}")
lines += ["}", f'REGION_ALIAS("CODE", {code});', f'REGION_ALIAS("DATA", {data});',
          f'stack_bytes = {1024 if boot else 2048};']
(out/"regions.ld").write_text("\n".join(lines)+"\n")
prefix = os.environ.get("CROSS_COMPILE","riscv64-unknown-elf-")
def run(tool,*params,**kw):
    subprocess.run([prefix+tool,*params],cwd=out,check=True,**kw)

runtime = [rt/"start.S",rt/"memory.c"]
sources = [s.resolve() for s in args.sources] or [root/"software/examples/smoke.c"]
if args.mode == "jump":
    if args.sources: parser.error("jump uses the built-in ROM shim")
    runtime = []
    sources = [root/"software/examples/jump.S",
               f"-Wl,--defsym=app_entry={regions['MAIN_RAM'][0]}"]
run("gcc","-march="+args.isa,"-mabi=ilp32","-Os", *(["-g"] if args.app_name else []), "-ffreestanding","-fno-builtin",
    "-fno-tree-loop-distribute-patterns","-nostdlib","-static","-msmall-data-limit=0",
    "-I",root/"software/bsp/include","-T",rt/"image.ld","-Wl,--build-id=none,-Map=image.map",
    *("-I"+str(d.resolve()) for d in args.includes),
    *("-D"+d for d in args.defines),*runtime,*sources,"-lgcc","-o","image.elf")
run("size","image.elf")
run("objcopy","-O","binary","image.elf","image.bin")
with (out/"image.dump").open("w") as f:
    run("objdump","-d","-M","no-aliases","image.elf",stdout=f)
payload = (out/"image.bin").read_bytes()
limit = regions[code][1]
if not 0 < len(payload) <= limit:
    raise SystemExit("invalid image size")
image = payload.ljust(limit,b"\0")
with (out/"image.mem").open("w") as f:
    for i in range(0,limit,4):
        print(image[i:i+4][::-1].hex(),file=f)
print(out)
