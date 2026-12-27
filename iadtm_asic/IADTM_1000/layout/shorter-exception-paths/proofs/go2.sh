# name top "goldfiles" goldparam "gatefiles" gateparam
n=$1; top=$2
cat > $n.ys <<Y
read_slang --top $top -DSYNTHESIS --allow-use-before-declare $4 $3
hierarchy -top $top; proc; setattr -mod -unset keep_hierarchy *; flatten; opt -full; memory_map; opt -full; async2sync; dffunmap; expose -evert t:floating_point t:fp_*; clean; rename $top gold; design -stash gold
read_slang --top $top -DSYNTHESIS --allow-use-before-declare $6 $5
hierarchy -top $top; proc; setattr -mod -unset keep_hierarchy *; flatten; opt -full; memory_map; opt -full; async2sync; dffunmap; expose -evert t:floating_point t:fp_*; clean; rename $top gate; design -stash gate
design -copy-from gold gold; design -copy-from gate gate
equiv_make gold gate equiv; hierarchy -top equiv; opt_clean; equiv_struct; equiv_simple -short; equiv_induct -seq 2; equiv_status
Y
timeout 500 /root/asic/bin/yosys-slang -q -l $n.log -s $n.ys > $n.out 2>&1; echo "$n rc $? | $(grep -E 'Found|equivalence|Unproven|ERROR|proven' $n.log $n.out | tail -3 | cut -c1-200)"
