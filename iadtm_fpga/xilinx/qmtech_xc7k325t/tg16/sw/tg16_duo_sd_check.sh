#!/bin/bash
# Author: Kyle D. Gilsdorf
# The cards of make duo_sd_check: tg16_duo_sd_check.sh BUILD_DIR TG16_SW ZEDBOARD_SW.
# Makes each image, runs hvl/tg16_duo_sd_tb.sv on them side by side, and fails if any fails.
# One card carries the whole 1 MB; to keep the rest short they carry its first 64 KB, over a
# DDR that holds other bytes there and the test HuCard above.
set -eu
cd "$1"; sw=$2; zsw=$3
image() { python3 "$zsw/zedboard_sd_image.py" "$@" > /dev/null; }

python3 "$sw/tg16_bank_test.py" bank.pce
python3 "$sw/tg16_cart_image.py" bank.pce bank.bin plain.bin > /dev/null
{ printf '\001'; head -c 511 /dev/zero; } > syscard.bin
head -c 1048576 /dev/urandom > other.bin
{ printf IADTMPCE; head -c 5112 /dev/urandom; } > disc.img          # A header and a little more
A=0x10000000; T=0x10140000
image hucard.img  TG16DUO bank.bin@$A plain.bin@$T
head -c 65536 bank.bin > part.bin
{ head -c 65536 other.bin; tail -c +65537 bank.bin; } > holed.bin
image short.img   TG16DUO part.bin@$A plain.bin@$T
image typed.img   TG16DUO part.bin@$A syscard.bin@$T --after disc.img
image sgx.img     TG16SGX part.bin@$A plain.bin@$T
image hubuild.img TG16    bank.bin@0

names=(); pids=()
run() {     # name, simulator, plusargs
    local n=$1 s=$2; shift 2
    "./sim_$s" "$@" > "run_$n.log" 2>&1 & names+=("$n"); pids+=($!)
}
run hucard     duo +SD_IMAGE=hucard.img +DDR_LOAD=other.bin +EXPECT=bank.bin +LOADED=1 +HUCARD=1 +WRONG_MIN=0 +WRONG_MAX=0
run syscard_cd duo +SD_IMAGE=typed.img +DDR_LOAD=holed.bin +EXPECT=bank.bin +LOADED=1 +HUCARD=0 +WRONG_MIN=48 +WRONG_MAX=56 +DISC +RESET_RUN
run resets     duo +SD_IMAGE=short.img +DDR_LOAD=holed.bin +EXPECT=bank.bin +LOADED=1 +HUCARD=1 +WRONG_MIN=0 +WRONG_MAX=0 +RESET_LOAD=4 +RESET_RUN
run disc       duo +SD_IMAGE=disc.img +DDR_LOAD=bank.bin +EXPECT=bank.bin +WRONG_MIN=48 +WRONG_MAX=56 +DISC +RESET_RUN
run other_tag  duo +SD_IMAGE=hubuild.img +DDR_LOAD=bank.bin +EXPECT=bank.bin +WRONG_MIN=48 +WRONG_MAX=56 +RESET_RUN
run sgx_on_duo duo +SD_IMAGE=sgx.img +DDR_LOAD=bank.bin +EXPECT=bank.bin +WRONG_MIN=48 +WRONG_MAX=56
run no_card    duo +NO_CARD +DDR_LOAD=bank.bin +EXPECT=bank.bin +WRONG_MIN=48 +WRONG_MAX=56 +RESET_RUN
run sgx        sgx +SD_IMAGE=sgx.img +DDR_LOAD=holed.bin +EXPECT=bank.bin +LOADED=1 +HUCARD=1 +WRONG_MIN=0 +WRONG_MAX=0 +RESET_RUN
run duo_on_sgx sgx +SD_IMAGE=hucard.img +DDR_LOAD=bank.bin +EXPECT=bank.bin +WRONG_MIN=0 +WRONG_MAX=0 +RESET_RUN
bad=0
for i in "${!pids[@]}"; do
    if wait "${pids[$i]}"; then r=PASS; else r=FAIL; bad=1; fi
    printf '%-11s %s  %s\n' "${names[$i]}" $r "$(grep -E '^tg16_duo_sd_tb:|FAIL:' "run_${names[$i]}.log" | tr '\n' ' ')"
done
exit $bad
