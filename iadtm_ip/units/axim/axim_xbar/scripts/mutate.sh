#!/bin/bash
# Mutation check: each injected RTL bug must make the testbench FAIL.
# usage: ./mutate.sh [name-regex]   (writes results to scripts/mutation_results.txt)
FILTER=${1:-.}
mut() {  # name file python-replace-old python-replace-new
  local name=$1 file=$2 old=$3 new=$4
  echo "$name" | grep -qE "$FILTER" || return 0
  local d=/tmp/mut/$name; rm -rf $d; mkdir -p $d; cp hdl/*.sv $d/
  python3 - "$d/$file" "$old" "$new" <<'PY'
import sys; p,o,n=sys.argv[1:]; s=open(p).read()
assert o in s, "pattern not found: "+o; open(p,'w').write(s.replace(o,n,1))
PY
  local out; out=$(RTL=$d BUILD=/tmp/mut/$name/build REBUILD=1 timeout 300 scripts/run.sh 3 150 2 0 1 2 2>&1)
  local res
  if echo "$out" | grep -q "TEST PASSED"; then res="SURVIVED (bad)"
  elif echo "$out" | grep -q "TEST FAILED"; then res="caught"
  else res="BUILD/RUN ERROR"; fi
  local why; why=$(echo "$out" | grep -m1 -E "ERROR|FAILED" | sed 's/^\[[0-9]*\] //' | cut -c1-90)
  printf "%-28s %-16s %s\n" "$name" "$res" "$why"
}
{
mut no_lane_mask        axim_sync_sram.sv "s_wstrb & lane_mask(a_addr[LB-1:0], a_size)" "s_wstrb"
mut no_zero_strb_skip   axim_sync_sram.sv "w_hs && !w_over && (|strb_eff)" "w_hs && !w_over"
mut bw_n_polarity       axim_sync_sram.sv "sram_bw_n <= wr_issue ? ~strb_eff : '1;" "sram_bw_n <= wr_issue ? strb_eff : '1;"
mut bw_lane_swap        axim_sync_sram.sv "sram_bw_n <= wr_issue ? ~strb_eff : '1;" "sram_bw_n <= wr_issue ? ~{strb_eff[3:0], strb_eff[7:4]} : '1;"
mut no_turnaround       axim_sync_sram.sv "wire wr_ok = !rd_inflight;" "wire wr_ok = 1'b1;"
mut wrap_as_incr        axim_sync_sram.sv "B_WRAP:  return (a & ~wm) | ((al + inc) & wm);" "B_WRAP:  return al + inc;"
mut read_latency_short  axim_sync_sram.sv "localparam int LAT = PL + 1;" "localparam int LAT = PL;"
mut wlast_early_ok      axim_sync_sram.sv "if (s_wlast) begin" "if (s_wlast || a_rem == 8'd0) begin"
mut no_grant_lock       axim_xbar_arb.sv    "locked   <= 1'b1;" "locked   <= 1'b0;"
mut no_single_target    axim_xbar.sv      "aw_stall  = (wr_cnt[m] != '0 && aw_tgt[m] != wr_cur[m]) ||" "aw_stall  = 1'b0 ||"
mut no_single_target_rd axim_xbar.sv      "ar_stall  = (rd_cnt[m] != '0 && ar_tgt[m] != rd_cur[m]) ||" "ar_stall  = 1'b0 ||"
mut w_ignores_aw_order  axim_xbar.sv      "w_sel[s]     = wo_head[s];" "w_sel[s]     = (s_wvalid[1] && !wt_empty[1] && wt_head[1] == TW'(s)) ? 1'b1 : 1'b0;"
mut decode_off_by_one   axim_xbar.sv      "t = TW'(NS);" "t = TW'(0);"
} | tee scripts/mutation_results.txt
