#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
verilator --cc --exe --build --Mdir "$out" --top-module mul_probe \
    verification/ex/mul_probe.sv "$PWD/verification/ex/check_mul.cpp"
"$out/Vmul_probe"
