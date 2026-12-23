#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
out=build/m11/xsim
mkdir -p "$out"
FS_HZ=100000000 FS_OUT="$out/fw" sh tools/fs_build.sh
cp "$out/fw/rv32imc_zicsr_zifencei/boot/image.mem" "$out/boot.mem"
python3 - >"$out/files.f" <<'PY'
from pathlib import Path
def include(path):
    for s in Path(path).read_text().splitlines():
        if s.startswith("-f "): include(s[3:])
        elif s.endswith(".sv"): print(Path(s).resolve())
include("tools/io_soc.f")
PY
cd "$out"
xvlog --sv -i "$root/rtl/core" -f files.f "$root/rtl/debug/scan_dtm.sv" "$root/rtl/platform/davinci_soc.sv" "$root/verification/board/board_tb.sv"
xvlog "$(dirname "$(command -v vivado)")/../data/verilog/src/glbl.v"
for debug in 1 0; do
    name=board_sim$debug
    xelab -L unisims_ver -L secureip board_tb glbl -generic_top DEBUG_EN="$debug" -s "$name" -timescale 1ns/1ps
    if [ "${COMPILE_ONLY:-0}" = 1 ]; then continue; fi
    xsim "$name" -runall -log "$name.log"
    grep -q '^PASS board .*boots=2' "$name.log"
    if grep -Eiq '^(fatal|error):|assertion failed' "$name.log"; then exit 1; fi
done
