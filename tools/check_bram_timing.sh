#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
verilator --binary -j 2 --assert --timing --Mdir "$tmp" --top-module bram_boundary_tb \
    verification/timing/bram_boundary_tb.sv > "$tmp/build.log" || { cat "$tmp/build.log"; exit 1; }
"$tmp/Vbram_boundary_tb"
