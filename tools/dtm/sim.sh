#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
mkdir -p build/m043/sim
cd build/m043/sim
lib=$(dirname "$(readlink -f "$(command -v xvlog)")")/../data/verilog/src
xvlog "$lib/glbl.v"
xvlog -sv "$root/rtl/debug/scan_dtm.sv" "$root/verification/dtm/probe.sv" "$root/verification/dtm/tb.sv"
xelab dtm_tb glbl -L unisims_ver -s scan
xsim scan -runall >result.log || { cat result.log; exit 1; }
cat result.log
grep -q '^PASS: USER2' result.log
