#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for mode in boot app; do python3 tools/firmware.py "$mode" --output "$tmp"; done
for bypass in 0 1; do
    verilator --binary -j 2 --assert --timing --Mdir "$tmp/$bypass" --top-module fabric_tb \
        "-GBYPASS=1'b$bypass" -f tools/fabric.f verification/bus/fabric_tb.sv \
        > "$tmp/compile.log" || { cat "$tmp/compile.log"; exit 1; }
    (cd "$tmp/rv32i" && "$tmp/$bypass/Vfabric_tb")
done
