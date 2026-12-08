# No HVL in This Unit

This unit builds the same RTL as [`../sipeed_sd_reader`](../sipeed_sd_reader) and
reuses its bench, [`../sipeed_sd_reader/hvl/sd_zedboard_tb.sv`](../sipeed_sd_reader/hvl/sd_zedboard_tb.sv),
with the card model in [`../iCESugar_sd_reader/hvl`](../iCESugar_sd_reader/hvl). Its file
list points there, so `make verilator_all` here runs that bench.
