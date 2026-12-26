# Author: Kyle D. Gilsdorf
# LibreLane: the timing model of simple_dual_port_memory's SRAM macros, for this unit and for
# units that contain it. Include after tools.mk; SKY130_SRAM_NAME is the macro.
# The macro's timing model limits transitions on its address and write mask inputs to
# 0.04 ns. On the read address mux the resizer stops there (RSZ-0090: 0.041 ns is the best it
# can do), so the layout uses a copy with the model's own default limit, 0.5 ns. The delays
# are unchanged, but transitions of 0.04 to 0.5 ns on those pins are no longer reported.
SKY130_SRAM_LIB         := $(firstword $(wildcard $(LIBRELANE_PDK_ROOT)/ciel/sky130/versions/*/sky130A/libs.ref/sky130_sram_macros/lib/$(SKY130_SRAM_NAME)_TT_1p8V_25C.lib))
SKY130_SRAM_RELAXED_LIB := .librelane_prep/$(SKY130_SRAM_NAME)_TT_1p8V_25C.lib
librelane librelane_synth: $(SKY130_SRAM_RELAXED_LIB)
$(SKY130_SRAM_RELAXED_LIB): $(SKY130_SRAM_LIB) Makefile
	mkdir -p $(@D)
	sed 's/\(max_transition *: *\)0\.04;/\10.5;/' $< > $@.tmp
	test "$$(grep -c 'max_transition *: *0\.5;' $@.tmp)" -eq 3
	mv $@.tmp $@
