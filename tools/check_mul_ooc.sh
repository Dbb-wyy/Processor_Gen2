#!/bin/sh
set -eu
root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
echo "OOC reports in $out"
cd "$out"
vivado -mode batch -source "$root/verification/ex/mul_probe.tcl"
