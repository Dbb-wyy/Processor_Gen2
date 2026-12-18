#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
mkdir -p build/m041
cd build/m041
vivado -mode batch -source "$root/tools/bscan/build.tcl"
