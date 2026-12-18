#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$PWD
mkdir -p build/m06_opt
cd build/m06_opt
# Full nonconstant contents so unused ROM addresses cannot collapse.
python3 - <<'PY'
import random
r=random.Random(35)
for name,words in [('rom',4096),('ram',32768)]:
    with open(name+'.mem','w') as f:
        for i in range(words):
            print('%08x'%r.getrandbits(32),file=f)
PY
vivado -mode batch -source "$root/verification/core/system_ooc.tcl"
