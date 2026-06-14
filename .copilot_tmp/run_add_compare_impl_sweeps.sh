#!/usr/bin/env bash
set -euo pipefail

ROOT=/NAS/users/kgilsdorf/IADTM
QUARTUS_BIN=/NAS/tools/altera/18.0/quartus/bin
OUT=/tmp/quartus_fp_add_compare_impl_$(date +%Y%m%d_%H%M%S)
mkdir -p "$OUT"
SUMMARY="$OUT/summary.tsv"
printf "operation\timpl\tmap_only_status\tle_map_only\tmap_only_pins\tmap\tfit\tsta\tle_timing\tfmax_mhz\n" > "$SUMMARY"

SV_SOURCES=(
  "$ROOT/iadtm_ip/units/math/fixed_point/hdl/fixed_point_add_subtract.sv"
  "$ROOT/iadtm_ip/units/math/fixed_point/hdl/fixed_point_compare.sv"
  "$ROOT/iadtm_ip/units/math/fixed_point/add/hdl"/*.sv
  "$ROOT/iadtm_ip/units/math/fixed_point/compare/hdl"/*.sv
)

run_impl() {
  local operation="$1"
  local impl="$2"
  local wrapper_mod="$3"

  local dmap="$OUT/${operation}_${impl}_maponly"
  local dtim="$OUT/${operation}_${impl}_timing"
  mkdir -p "$dmap" "$dtim"

  # Map-only (physical pins)
  printf 'QUARTUS_VERSION = "18.0"\nPROJECT_REVISION = "top"\n' > "$dmap/top.qpf"
  {
    echo 'set_global_assignment -name FAMILY "Cyclone IV E"'
    echo 'set_global_assignment -name DEVICE EP4CE6E22C8'
    echo 'set_global_assignment -name TOP_LEVEL_ENTITY top'
    echo 'set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files'
    for f in "${SV_SOURCES[@]}"; do
      echo "set_global_assignment -name SYSTEMVERILOG_FILE $f"
    done
    echo "set_global_assignment -name SYSTEMVERILOG_FILE $dmap/top.sv"
  } > "$dmap/top.qsf"

  if [[ "$operation" == "add_subtract" ]]; then
    cat > "$dmap/top.sv" <<SV
module top (
  input  wire        subtract,
  input  wire [31:0] a,
  input  wire [31:0] b,
  input  wire        ci,
  input  wire        signed_unsigned,
  output wire [31:0] c,
  output wire        co
);
fixed_point_add_subtract #(.D(32), .TOP("$impl")) dut (
  .subtract(subtract), .a(a), .b(b), .ci(ci), .signed_unsigned(signed_unsigned), .c(c), .co(co)
);
endmodule
SV
  else
    cat > "$dmap/top.sv" <<SV
module top (
  input  wire [31:0] a,
  input  wire [31:0] b,
  input  wire        signed_unsigned,
  output wire        gt,
  output wire        eq,
  output wire        lt
);
fixed_point_compare #(.D(32), .TOP("$impl")) dut (
  .a(a), .b(b), .signed_unsigned(signed_unsigned), .gt(gt), .eq(eq), .lt(lt)
);
endmodule
SV
  fi

  set +e
  "$QUARTUS_BIN/quartus_map" --read_settings_files=off --write_settings_files=off "$dmap/top" -c top > "$dmap/map.log" 2>&1
  rc_map_only=$?
  set -e

  map_only_status=FAIL
  [[ $rc_map_only -eq 0 ]] && map_only_status=OK

  le_map_only=NA
  pins_map_only=NA
  if [[ -f "$dmap/output_files/top.map.summary" ]]; then
    le_map_only=$(grep -E '^Total logic elements' "$dmap/output_files/top.map.summary" | sed -E 's/.*: *([0-9,]+).*/\1/' | tr -d ',' || true)
    pins_map_only=$(grep -E '^Total pins' "$dmap/output_files/top.map.summary" | sed -E 's/.*: *([0-9,]+).*/\1/' | tr -d ',' || true)
    [[ -z "$le_map_only" ]] && le_map_only=NA
    [[ -z "$pins_map_only" ]] && pins_map_only=NA
  fi

  # Timing run (virtual pins)
  printf 'QUARTUS_VERSION = "18.0"\nPROJECT_REVISION = "top"\n' > "$dtim/top.qpf"
  {
    echo 'set_global_assignment -name FAMILY "Cyclone IV E"'
    echo 'set_global_assignment -name DEVICE EP4CE6E22C8'
    echo 'set_global_assignment -name TOP_LEVEL_ENTITY top'
    echo 'set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files'
    echo 'set_global_assignment -name SDC_FILE top.sdc'
    echo 'set_instance_assignment -name VIRTUAL_PIN ON -to *'
    for f in "${SV_SOURCES[@]}"; do
      echo "set_global_assignment -name SYSTEMVERILOG_FILE $f"
    done
    echo "set_global_assignment -name SYSTEMVERILOG_FILE $dtim/top.sv"
  } > "$dtim/top.qsf"

  cp "$dmap/top.sv" "$dtim/top.sv"
  cat > "$dtim/top.sdc" <<'SDC'
create_clock -name virt_clk -period 10.000
set_input_delay -clock virt_clk 0 [all_inputs]
set_output_delay -clock virt_clk 0 [all_outputs]
SDC

  set +e
  "$QUARTUS_BIN/quartus_map" --read_settings_files=off --write_settings_files=off "$dtim/top" -c top > "$dtim/map.log" 2>&1
  rc_map=$?
  map_status=FAIL
  [[ $rc_map -eq 0 ]] && map_status=OK

  fit_status=SKIP
  sta_status=SKIP
  if [[ "$map_status" == "OK" ]]; then
    "$QUARTUS_BIN/quartus_fit" --read_settings_files=off --write_settings_files=off "$dtim/top" -c top > "$dtim/fit.log" 2>&1
    rc_fit=$?
    fit_status=FAIL
    [[ $rc_fit -eq 0 ]] && fit_status=OK
    if [[ "$fit_status" == "OK" ]]; then
      "$QUARTUS_BIN/quartus_sta" "$dtim/top" -c top > "$dtim/sta.log" 2>&1
      rc_sta=$?
      sta_status=FAIL
      [[ $rc_sta -eq 0 ]] && sta_status=OK
    fi
  fi
  set -e

  le_timing=NA
  if [[ -f "$dtim/output_files/top.fit.summary" ]]; then
    le_timing=$(grep -E '^Total logic elements' "$dtim/output_files/top.fit.summary" | sed -E 's/.*: *([0-9,]+).*/\1/' | tr -d ',' || true)
    [[ -z "$le_timing" ]] && le_timing=NA
  fi

  fmax=NA
  if [[ -f "$dtim/output_files/top.sta.summary" ]]; then
    worst_slack=$(awk '/^Slack/ {if (min=="" || $3 < min) min=$3} END{print min}' "$dtim/output_files/top.sta.summary")
    if [[ -n "$worst_slack" ]]; then
      fmax=$(awk -v s="$worst_slack" 'BEGIN {printf "%.3f", 1000/(10 - s)}')
    fi
  fi

  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
    "$operation" "$impl" "$map_only_status" "$le_map_only" "$pins_map_only" "$map_status" "$fit_status" "$sta_status" "$le_timing" "$fmax" >> "$SUMMARY"

  echo "$operation/$impl map_only=$map_only_status le_map=$le_map_only pins=$pins_map_only map=$map_status fit=$fit_status sta=$sta_status le_timing=$le_timing fmax=$fmax"
}

ADD_IMPLS=(
  ripple_carry_add
  carry_look_ahead_add
  block_carry_look_ahead_add
  carry_skip_add
  carry_save_add
  carry_select_add
  kogge_stone_add
  brent_kung_add
)
COMPARE_IMPLS=(
  behavioral
  subtraction
  parallel_prefix
)

for impl in "${ADD_IMPLS[@]}"; do
  run_impl add_subtract "$impl" fixed_point_add_subtract
done
for impl in "${COMPARE_IMPLS[@]}"; do
  run_impl compare "$impl" fixed_point_compare
done

echo "OUT=$OUT"
cat "$SUMMARY"
