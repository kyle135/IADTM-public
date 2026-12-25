# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := display
UNIT_NAME  := dvi
TOP_NAME   := dvi_tx
FPGA_SYNTH_TOP := $(TOP_NAME)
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
# whole dvi_tx with it (virtex5_tx_check). Every run must print SIMULATION PASS, and TRCE
# must report no timing errors.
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

virtex5_check: virtex5_rtl_check virtex5_gate_check virtex5_tx_check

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

$(V5_DIR)/gate/$(V5_TOP)_timesim.v: $(V5_HDL) $(V5_HVL) $(V5_UCF)
	mkdir -p $(V5_DIR)/gate
	cd $(V5_DIR)/gate && $(XILINX_ISE_SYNTH_SV2V) -D XILINX_ISE --top $(V5_TOP) -w $(V5_TOP).v $(V5_HDL) $(V5_HVL)
	cd $(V5_DIR)/gate && printf 'verilog work "%s.v"\n' $(V5_TOP) > $(V5_TOP).prj
	cd $(V5_DIR)/gate && printf 'run\n-ifn %s.prj\n-ifmt mixed\n-ofn %s.ngc\n-ofmt NGC\n-p %s\n-top %s\n-iobuf YES\n' \
		$(V5_TOP) $(V5_TOP) $(V5_PART) $(V5_TOP) > $(V5_TOP).xst
	cd $(V5_DIR)/gate && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/xst -ifn $(V5_TOP).xst -ofn $(V5_TOP).syr > xst.log
	cd $(V5_DIR)/gate && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/ngdbuild -p $(V5_PART) -uc $(V5_UCF) $(V5_TOP).ngc $(V5_TOP).ngd > ngdbuild.log
	cd $(V5_DIR)/gate && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/map -w -p $(V5_PART) -o $(V5_TOP)_map.ncd $(V5_TOP).ngd $(V5_TOP).pcf > map.log
	cd $(V5_DIR)/gate && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/par -w $(V5_TOP)_map.ncd $(V5_TOP).ncd $(V5_TOP).pcf > par.log
	cd $(V5_DIR)/gate && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/trce -v 10 -o $(V5_TOP).twr $(V5_TOP).ncd $(V5_TOP).pcf > trce.log
	grep -E 'Timing errors: 0 ' $(V5_DIR)/gate/$(V5_TOP).twr
	cd $(V5_DIR)/gate && $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/netgen -w -sim -ofmt verilog -sdf_anno true \
		-pcf $(V5_TOP).pcf $(V5_TOP).ncd $(V5_TOP)_timesim.v > netgen.log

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

.PHONY: clean verilator_all xilinx_all questa_all virtex5_check virtex5_rtl_check virtex5_gate_check virtex5_tx_check
