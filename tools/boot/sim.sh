#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
sh tools/boot/images.sh
python3 tools/boot/frames.py
verilator --binary --assert --timing -j 3 --Mdir build/m09/obj --top-module loader_tb \
    -f tools/soc.f rtl/platform/davinci_loader.sv verification/boot/loader_tb.sv >build/m09/compile.log
cd build/m09
./obj/Vloader_tb | tee sim.log
grep -q '^PASS: G2U1' sim.log
