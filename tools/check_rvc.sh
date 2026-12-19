#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/m08c
verilator --cc --exe --build -j 2 --Mdir build/m08c/obj --top-module expand16 \
    rtl/core/expand16.sv "$PWD/verification/rvc/check.cpp" >build/m08c/compile.log
cd build/m08c
obj/Vexpand16 >actual.txt
python3 ../../verification/rvc/check.py
