# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := display
UNIT_NAME  := dvi
TOP_NAME   := dvi_tx
FPGA_SYNTH_TOP := $(TOP_NAME)
# The TMDS encoder does not fit in one 10 ns clock at sky130's slow corner
LIBRELANE_SLANG_OPTS := -G ENCODER_PIPELINE=1
# Without this, timing repair can stop on ODB-0445: OpenROAD cannot undo a change to a clock
# net that has the double-spacing rule
LIBRELANE_CONFIG_OVERRIDES := CTS_APPLY_NDR=none
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
TOPS              := tmds_encoder dvi_serializer dvi_tx
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -rf obj_dir_*
	-rm -f *_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp
	-rm -rf $(V5_DIR)
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

#----------------------------------------------------------------------------------------
# VER-016: dvi_serializer's VIRTEX5 path (Virtex-5 OSERDES pair) against GENERIC, in
# Questa: first over the UNISIM OSERDES model, then as ISE's post-PAR SIMPRIM netlist
# with SDF timing for the ML505's part (XST, NGDBuild, MAP, PAR, TRCE, netgen); then the
# whole dvi_tx with it (virtex5_tx_check), the whole dvi_tx through MAP and PAR with
# LVDS_25 pairs (virtex5_tx_par), and that post-route netlist with SDF for one 640x480
# frame (virtex5_tx_gate_check, about 5 minutes). Every run must print SIMULATION PASS,
# and TRCE must report no timing errors.
V5_DIR      := .virtex5_check
V5_TOP      := dvi_serializer_v5_top
V5_PART     := $(XILINX_ISE_SYNTH_PART)
V5_XSRC     := $(XILINX_ISE_HOME)/verilog/src
V5_HDL      := $(abspath hdl/dvi_serializer.sv)
V5_HVL      := $(abspath hvl/$(V5_TOP).sv)
V5_TB       := $(abspath hvl/dvi_serializer_v5_tb.sv)
V5_UCF      := $(abspath hvl/$(V5_TOP).ucf)
V5_VSIM_DO  := "onerror {quit -f}; run -all; quit -f"
V5_PASS     = grep -q 'SIMULATION PASS' $(1) && ! grep -qE 'SIMULATION FAIL|MISMATCH|\*\* (Error|Fatal)' $(1)

virtex5_check: virtex5_rtl_check virtex5_gate_check virtex5_tx_check virtex5_tx_par virtex5_tx_gate_check

# The whole dvi_tx with TECHNOLOGY="VIRTEX5" (OSERDES serializers, OBUFDS pads) in
# hvl/dvi_tx_tb.sv, beside its four portable instances, over the UNISIM models.
virtex5_tx_check:
	mkdir -p $(V5_DIR)/tx
	cd $(V5_DIR)/tx && $(VLIB) work > vlib.log
	cd $(V5_DIR)/tx && $(VLOG) -work work -sv +define+DVI_TX_VIRTEX5 \
		$(addprefix +incdir+,$(call to_win_list,$(VERILOG_INCLUDE))) \
		$(call to_win,$(V5_XSRC)/glbl.v) $(call to_win,$(V5_XSRC)/unisims/OSERDES.v) \
		$(call to_win,$(V5_XSRC)/unisims/OBUFDS.v) \
		$(call to_win_list,$(VERILOG_HDL_FILES)) $(call to_win,$(abspath hvl/dvi_tx_tb.sv)) > vlog.log
	cd $(V5_DIR)/tx && $(VSIM) -c -t ps work.dvi_tx_tb work.glbl \
		-do $(V5_VSIM_DO) < /dev/null > vsim.log; true
	grep -E '^# \[dvi_tx_tb\]' $(V5_DIR)/tx/vsim.log
	grep -q 'VIRTEX5 lat 1: [1-9][0-9]* frames, [1-9][0-9]* pixels, 0 errors' $(V5_DIR)/tx/vsim.log
	grep -q 'dvi_tx_tb\] SIMULATION PASS' $(V5_DIR)/tx/vsim.log && ! grep -qE 'SIMULATION FAIL|\*\* (Error|Fatal)' $(V5_DIR)/tx/vsim.log

virtex5_rtl_check:
	mkdir -p $(V5_DIR)/rtl
	cd $(V5_DIR)/rtl && $(VLIB) work > vlib.log
	cd $(V5_DIR)/rtl && $(VLOG) -work work -sv \
		$(call to_win,$(V5_XSRC)/glbl.v) $(call to_win,$(V5_XSRC)/unisims/OSERDES.v) \
		$(call to_win,$(V5_HDL)) $(call to_win,$(V5_HVL)) $(call to_win,$(V5_TB)) > vlog.log
	cd $(V5_DIR)/rtl && $(VSIM) -c -t ps work.dvi_serializer_v5_tb work.glbl \
		-do $(V5_VSIM_DO) < /dev/null > vsim.log; true
	grep -E '^# \[dvi_serializer_v5_tb\]|MISMATCH' $(V5_DIR)/rtl/vsim.log
	$(call V5_PASS,$(V5_DIR)/rtl/vsim.log)

# ISE build for xc5vlx50t: $(1) directory, $(2) top, $(3) sources, $(4) UCF. sv2v, XST,
# NGDBuild, MAP, PAR and TRCE; it stops unless TRCE reports 0 timing errors.
define V5_ISE_BUILD
	mkdir -p $(1)
	cd $(1) && $(XILINX_ISE_SYNTH_SV2V) -D XILINX_ISE $(addprefix -I ,$(VERILOG_INCLUDE)) --top $(2) -w $(2).v $(3)
	sed -i 's/function automatic /function /g' $(1)/$(2).v
	cd $(1) && printf 'verilog work "%s.v"\n' $(2) > $(2).prj
	cd $(1) && printf 'run\n-ifn %s.prj\n-ifmt mixed\n-ofn %s.ngc\n-ofmt NGC\n-p %s\n-top %s\n-iobuf YES\n' \
		$(2) $(2) $(V5_PART) $(2) > $(2).xst
	cd $(1) && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/xst -ifn $(2).xst -ofn $(2).syr > xst.log
	cd $(1) && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/ngdbuild -p $(V5_PART) -uc $(4) $(2).ngc $(2).ngd > ngdbuild.log
	cd $(1) && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/map -w -p $(V5_PART) -o $(2)_map.ncd $(2).ngd $(2).pcf > map.log
	cd $(1) && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/par -w $(2)_map.ncd $(2).ncd $(2).pcf > par.log
	cd $(1) && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/trce -v 10 -o $(2).twr $(2).ncd $(2).pcf > trce.log
	grep -E 'Timing errors: 0 ' $(1)/$(2).twr
endef

$(V5_DIR)/gate/$(V5_TOP)_timesim.v: $(V5_HDL) $(V5_HVL) $(V5_UCF)
	$(call V5_ISE_BUILD,$(V5_DIR)/gate,$(V5_TOP),$(V5_HDL) $(V5_HVL),$(V5_UCF))
	cd $(V5_DIR)/gate && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/netgen -w -sim -ofmt verilog -sdf_anno true \
		-pcf $(V5_TOP).pcf $(V5_TOP).ncd $(V5_TOP)_timesim.v > netgen.log

# The whole dvi_tx with VIRTEX5 through MAP and PAR (hvl/dvi_tx_v5_top.sv, LVDS_25
# pairs): it must meet timing and hold 8 OSERDES and 4 OBUFDS, every pair on a P/N pin
# pair at LVDS_25.
V5_TX_TOP := dvi_tx_v5_top
V5_TX_DIR := $(V5_DIR)/tx_par

virtex5_tx_par:
	$(call V5_ISE_BUILD,$(V5_TX_DIR),$(V5_TX_TOP),$(VERILOG_HDL_FILES) $(abspath hvl/$(V5_TX_TOP).sv),$(abspath hvl/$(V5_TX_TOP).ucf))
	grep -E 'All constraints were met|Number of OSERDESs|Number of bonded IOBs' $(V5_TX_DIR)/$(V5_TX_TOP).twr $(V5_TX_DIR)/$(V5_TX_TOP)_map.mrp
	grep -qE 'Number of OSERDESs: +8$$' $(V5_TX_DIR)/$(V5_TX_TOP)_map.mrp
	awk -F'|' -f $(abspath hvl/dvi_tx_v5_pads.awk) $(V5_TX_DIR)/$(V5_TX_TOP)_pad.txt
	cd $(V5_TX_DIR) && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/netgen -w -sim -ofmt verilog -sdf_anno true \
		-pcf $(V5_TX_TOP).pcf $(V5_TX_TOP).ncd $(V5_TX_TOP)_timesim.v > netgen.log

# That post-route netlist, with SDF, checked for one whole 640x480 frame by dvi_tx_tb's
# receiver model (hvl/dvi_tx_v5_gate_tb.sv). Needs virtex5_tx_par's build.
virtex5_tx_gate_check:
	test -f $(V5_TX_DIR)/$(V5_TX_TOP)_timesim.v || $(MAKE) --no-print-directory virtex5_tx_par
	cd $(V5_TX_DIR) && $(VLIB) work > vlib.log
	cd $(V5_TX_DIR) && $(VLOG) -work work -sv \
		-y $(call to_win,$(V5_XSRC)/simprims) +libext+.v \
		$(call to_win,$(V5_XSRC)/glbl.v) $(V5_TX_TOP)_timesim.v \
		$(call to_win,$(abspath hvl/dvi_tx_tb.sv)) $(call to_win,$(abspath hvl/dvi_tx_v5_gate_tb.sv)) > vlog.log
	cd $(V5_TX_DIR) && $(VSIM) -c -t ps +transport_int_delays +pulse_int_e/0 +pulse_int_r/0 \
		work.dvi_tx_v5_gate_tb work.glbl -do $(V5_VSIM_DO) < /dev/null > vsim.log; true
	grep -E '^# \[(dvi_tx_v5_gate_tb|VIRTEX5 netlist)\]|MISMATCH|SDF Back' $(V5_TX_DIR)/vsim.log | head -20
	$(call V5_PASS,$(V5_TX_DIR)/vsim.log)

virtex5_gate_check: $(V5_DIR)/gate/$(V5_TOP)_timesim.v
	cd $(V5_DIR)/gate && $(VLIB) work > vlib.log
	cd $(V5_DIR)/gate && $(VLOG) -work work -sv +define+GATE \
		-y $(call to_win,$(V5_XSRC)/simprims) +libext+.v \
		$(call to_win,$(V5_XSRC)/glbl.v) $(V5_TOP)_timesim.v \
		$(call to_win,$(V5_HDL)) $(call to_win,$(V5_TB)) > vlog.log
	cd $(V5_DIR)/gate && $(VSIM) -c -t ps +transport_int_delays +pulse_int_e/0 +pulse_int_r/0 \
		work.dvi_serializer_v5_tb work.glbl -do $(V5_VSIM_DO) < /dev/null > vsim.log; true
	grep -E '^# \[dvi_serializer_v5_tb\]|MISMATCH|SDF' $(V5_DIR)/gate/vsim.log | head -20
	$(call V5_PASS,$(V5_DIR)/gate/vsim.log)

.PHONY: clean verilator_all xilinx_all questa_all virtex5_check virtex5_rtl_check virtex5_gate_check virtex5_tx_check virtex5_tx_par virtex5_tx_gate_check
