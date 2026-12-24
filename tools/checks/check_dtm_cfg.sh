#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
# Never initialize an adapter or touch USB in the offline check.
openocd -c 'adapter driver dummy' \
   -f config/openocd/xc7-dtm.cfg -c 'targets' -c 'shutdown'
