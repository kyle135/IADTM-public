#!/bin/bash
# Regression: SRAM timing configs x seeds. Results -> regress_results.txt
NOPS=${NOPS:-400}
{
printf "%-22s %-6s %-8s %s\n" "config(PL0,WL0,PL1,WL1)" "seed" "result" "cycles"
for cfg in "2 0 1 2" "1 0 2 2" "2 1 1 0" "3 2 2 1"; do
  for seed in 1 2 3 4 5; do
    out=$(scripts/run.sh $seed $NOPS $cfg 2>&1)
    r=$(echo "$out" | grep -q "TEST PASSED" && echo PASS || echo FAIL)
    c=$(echo "$out" | grep -o "cycles=[0-9]*" | cut -d= -f2)
    printf "%-22s %-6s %-8s %s\n" "$cfg" "$seed" "$r" "$c"
    [ $r = FAIL ] && echo "$out" | grep -m3 ERROR
  done
done
} | tee scripts/regress_results.txt
