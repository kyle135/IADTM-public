# rcx.tcl: wire resistance and capacitance of the detailed routes (IN); C: nom, min or max; OUT: SPEF file
read_db $::env(IN)
define_process_corner -ext_model_index 0 X
extract_parasitics -ext_model_file /root/asic/pdk/share/pdk/sky130A/libs.tech/openlane/rules.openrcx.sky130A.$::env(C).calibre -lef_res
write_spef $::env(OUT)
puts RCXDONE
