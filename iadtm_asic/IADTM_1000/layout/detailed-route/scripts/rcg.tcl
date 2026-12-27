# rcg.tcl: rc.tcl times 0.92, for estimates on a global route: its wires come out longer than the detailed ones, and
# with this factor the worst path of the layout in d6/ gets the slack its extracted wires gave (about -2.4 ns)
foreach {l c r} {met1 1.92e-4 9.10e-4 met2 1.61e-4 8.53e-4 met3 2.03e-4 1.86e-4 met4 1.86e-4 1.67e-4 met5 2.30e-4 1.87e-5} { set_layer_rc -layer $l -capacitance [expr {0.92*$c}] -resistance [expr {0.92*$r}] }
set_wire_rc -signal -layers {met1 met2 met3 met4}
set_wire_rc -clock -layers {met3 met4 met5}
