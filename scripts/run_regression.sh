#!/bin/sh
# Optional (Linux / WSL with Icarus Verilog): run every testbench
cd "$(dirname "$0")/.." || exit 1
for t in tb/*_tb.v; do
    n=$(basename "$t" .v)
    iverilog -g2001 -Wall -o /tmp/$n.vvp -s $n rtl/*.v "$t" || { echo "$n: COMPILE ERROR"; continue; }
    (cd /tmp && vvp $n.vvp | grep -E "PASS|FAIL|TIMEOUT")
done
