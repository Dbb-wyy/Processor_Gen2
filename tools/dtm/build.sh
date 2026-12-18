#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
mkdir -p build/m043
cd build/m043
vivado -mode batch -source "$root/tools/dtm/build.tcl"
