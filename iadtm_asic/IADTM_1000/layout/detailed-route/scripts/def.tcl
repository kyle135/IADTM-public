# def.tcl: the routed layout as DEF, for reading each net's wire length by layer
read_db $::env(IN)
write_def $::env(OUT)
puts DEFDONE
