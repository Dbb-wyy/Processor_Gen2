#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
python3 tools/firmware.py jump --output build/m07
python3 tools/firmware.py app software/examples/hello.c --output build/m07
cmp -s build/m07/rv32i/jump/image.mem build/m07/jump.mem || cp build/m07/rv32i/jump/image.mem build/m07/jump.mem
cmp -s build/m07/rv32i/app/image.mem build/m07/app.mem || cp build/m07/rv32i/app/image.mem build/m07/app.mem
