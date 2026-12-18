#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
mkdir -p build/m041/sim
cd build/m041/sim
lib=$(dirname "$(readlink -f "$(command -v xvlog)")")/../data/verilog/src
xvlog "$lib/glbl.v"
xvlog -sv "$root/verification/bscan/probe.sv" "$root/verification/bscan/probe_tb.sv"
xelab probe_tb glbl -L unisims_ver -s scan
xsim scan -runall >result.log || { cat result.log; exit 1; }
cat result.log
grep -q '^PASS: USER2' result.log
