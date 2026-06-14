#!/usr/bin/env bash
set -u

cd /NAS/users/kgilsdorf/IADTM
QUARTUS_BIN=/NAS/tools/altera/18.0/quartus/bin
SRC=/tmp/quartus_fp_sta_all_20260612_220249/multiply_behavioral_multiply
DST=/tmp/quartus_sta_virtualpin_check3
rm -rf "$DST"
mkdir -p "$DST"
cp "$SRC/top.qpf" "$DST/top.qpf"
cp "$SRC/top.qsf" "$DST/top.qsf"
cp "$SRC/top.sdc" "$DST/top.sdc"
cp -r "$SRC/db" "$DST/db"
awk '1; /set_global_assignment -name SDC_FILE top.sdc/{print "set_instance_assignment -name VIRTUAL_PIN ON -to *"}' "$DST/top.qsf" > "$DST/top.qsf.new"
mv "$DST/top.qsf.new" "$DST/top.qsf"

set +e
"$QUARTUS_BIN/quartus_map" --read_settings_files=off --write_settings_files=off "$DST/top" -c top > "$DST/map.log" 2>&1
rc_map=$?
"$QUARTUS_BIN/quartus_fit" --read_settings_files=off --write_settings_files=off "$DST/top" -c top > "$DST/fit.log" 2>&1
rc_fit=$?
"$QUARTUS_BIN/quartus_sta" "$DST/top" -c top > "$DST/sta.log" 2>&1
rc_sta=$?
set -e

echo "DST=$DST"
echo "rc_map=$rc_map rc_fit=$rc_fit rc_sta=$rc_sta"
if [[ -f "$DST/output_files/top.fit.summary" ]]; then
  grep -E '^Total logic elements|^Total registers|^Total pins' "$DST/output_files/top.fit.summary"
fi
if [[ -f "$DST/output_files/top.sta.summary" ]]; then
  grep -E '^Slack' "$DST/output_files/top.sta.summary" | head -n 20
fi
