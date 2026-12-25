# make virtex5_tx_par: checks PAR's pad report (<top>_pad.txt, '|'-separated) for the four
# TMDS pairs of dvi_tx_v5_top: each at LVDS_25, P on an IOBM 'L..P' pin and N on the IOBS
# 'L..N' pin of the same pair and bank. Run as: awk -F'|' -f dvi_tx_v5_pads.awk <pad report>
{ for (i = 2; i <= 8; i++) gsub(/ /, "", $i) }
$3 ~ /^tmds_/ {
    k = $3; sub(/_[pn]/, "", k); p = ($3 ~ /_p/)
    if (!match($5, /_L[0-9]+[PN]_/)) { bad++; next }
    l = substr($5, RSTART + 2, RLENGTH - 4)
    if ($7 != "LVDS_25" || $4 != (p ? "IOBM" : "IOBS") || substr($5, RSTART + RLENGTH - 2, 1) != (p ? "P" : "N")) bad++
    pin[k, p] = l "/" $8; ks[k] = 1
}
END { for (k in ks) { n++; if (pin[k, 1] != pin[k, 0]) bad++ }
      if (n != 4) bad++
      printf "[virtex5_tx_par] %d TMDS pairs, %d placement errors\n", n, bad; exit bad > 0 }
