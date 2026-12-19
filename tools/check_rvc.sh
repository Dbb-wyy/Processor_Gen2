#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/m08c
verilator --cc --exe --build -j 2 --Mdir build/m08c/obj --top-module rvc_check \
    rtl/core/rv32i_pkg.sv rtl/core/expand16.sv verification/rvc/rvc_check.sv "$PWD/verification/rvc/check.cpp" >build/m08c/compile.log
cd build/m08c
obj/Vrvc_check >actual.txt
python3 ../../verification/rvc/check.py
