#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/m08
verilator --cc --exe --build -j 2 --Mdir build/m08/unit --top-module muldiv \
    rtl/core/muldiv.sv "$PWD/verification/muldiv/check.cpp" >build/m08/unit.log
build/m08/unit/Vmuldiv
