# leg.tcl: legalize the repaired placement and save it for post.tcl and the picture
read_db $::env(IN); detailed_placement; check_placement -verbose; write_db $::env(OUT)/placed.odb; report_design_area; puts LEGDONE
