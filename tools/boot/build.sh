#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
python3 tools/check_jtag.py
sh tools/boot/images.sh
cd build/m09
vivado -mode batch -source ../../tools/boot/build.tcl
