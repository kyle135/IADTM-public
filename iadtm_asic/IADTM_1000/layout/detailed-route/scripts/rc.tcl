# rc.tcl: resistance and capacitance per micron of each layer, fitted to the extracted wires of a detailed route
# (cal/fit.py). The library's own values leave out the coupling to neighbouring wires and came to half of this.
foreach {l c r} {met1 1.92e-4 9.10e-4 met2 1.61e-4 8.53e-4 met3 2.03e-4 1.86e-4 met4 1.86e-4 1.67e-4 met5 2.30e-4 1.87e-5} { set_layer_rc -layer $l -capacitance $c -resistance $r }
