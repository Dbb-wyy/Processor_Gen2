#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
python3 tools/check_jtag.py
sh tools/soc/sim.sh
cd build/m07
vivado -mode batch -source ../../tools/soc/build.tcl
