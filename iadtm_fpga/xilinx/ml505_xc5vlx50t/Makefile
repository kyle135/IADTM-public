# Author: Kyle D. Gilsdorf
BOARD_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
BUILD_DIR := $(BOARD_ROOT)/build

include ../../inc/tools.mk

SV2V    := $(SV2V_HOME)/bin/sv2v
ISE_BIN := $(XILINX_ISE_HOME)/bin/lin64
ISE_ENV := env -u LD_LIBRARY_PATH XILINX=$(XILINX_ISE_HOME)
PART    := xc5vlx50t-1-ff1136

IADTM_IP := $(IADTM_ROOT)/iadtm_ip

IADTM_IP_SOURCES := \
	$(IADTM_IP)/units/basic_synchronous_logic/debounce/hdl/debounce.sv \
	$(IADTM_IP)/units/apb/apb_uart/hdl/apb_uart.sv \
	$(IADTM_IP)/units/apb/apb_i2c/hdl/apb_i2c.sv \
	$(IADTM_IP)/units/apb/apb_ps2_controller/hdl/apb_ps2_controller.sv \
	$(IADTM_IP)/units/display/vga/hdl/vga_syn_counters.sv \
	$(IADTM_IP)/units/peripheral/uart/hdl/uart_timing_generator.sv \
	$(IADTM_IP)/units/peripheral/uart/hdl/uart_parallel_to_serial.sv \
	$(IADTM_IP)/units/peripheral/uart/hdl/uart_serial_to_parallel.sv \
	$(IADTM_IP)/units/peripheral/uart/hdl/uart_transmitter.sv \
	$(IADTM_IP)/units/peripheral/uart/hdl/uart_receiver.sv \
	$(IADTM_IP)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IADTM_IP)/units/memory/zbt_sram_controller/hdl/zbt_sram_controller.sv \
	$(IADTM_IP)/units/memory/zbt_sram_controller/hdl/sram_walking_bist.sv \
	$(IADTM_IP)/units/peripheral/sysace/hdl/sysace_mpu_controller.sv \
	$(IADTM_IP)/units/peripheral/sysace/hdl/sysace_bist.sv \
	$(IADTM_IP)/units/apb/hdl/ahb_to_apb_bridge.sv \
	$(IADTM_IP)/units/math/hdl/math_common_pkg.sv \
	$(IADTM_IP)/units/cpu/mips32_1x1/hdl/mips32_1x1.sv \
	$(IADTM_IP)/units/cpu/mips32_1/hdl/mips32_1_hdl_pkg.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_add_subtract.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_compare.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_count.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_logical.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_multiply_divide.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_divide.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_multiply.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_fast_add.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_shift.sv \
	$(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_and.sv \
	$(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_nor.sv \
	$(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_or.sv \
	$(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_xor.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/block_carry_look_ahead_add.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/carry_look_ahead_add.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/carry_save_add.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/carry_select_add.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/carry_skip_add.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/brent_kung_add.sv \
	$(IADTM_IP)/units/math/fixed_point/compare/hdl/behavioral_compare.sv \
	$(IADTM_IP)/units/math/fixed_point/compare/hdl/compare.sv \
	$(IADTM_IP)/units/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0.sv \
	$(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1.sv \
	$(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/fp_sqrt.sv \
	$(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/fp_convert.sv \
	$(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/fp_convert_d.sv \
	$(IADTM_IP)/units/math/fixed_point/count_leading/hdl/count_leading_ones.sv \
	$(IADTM_IP)/units/math/fixed_point/count_leading/hdl/count_leading_zeros.sv \
	$(IADTM_IP)/units/cpu/mips32_1/data_memory/hdl/data_memory.sv \
	$(IADTM_IP)/units/math/fixed_point/divide/hdl/divide.sv \
	$(IADTM_IP)/units/math/fixed_point/divide/hdl/digit_recurrence_divide.sv \
	$(IADTM_IP)/units/math/fixed_point/divide/hdl/goldschmidt_divide.sv \
	$(IADTM_IP)/units/math/fixed_point/divide/hdl/newton_raphson_divide.sv \
	$(IADTM_IP)/units/math/fixed_point/divide/hdl/non_restoring_divide.sv \
	$(IADTM_IP)/units/math/fixed_point/divide/hdl/radix4_srt_divide.sv \
	$(IADTM_IP)/units/math/fixed_point/divide/hdl/restoring_divide.sv \
	$(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_add_subtract.sv \
	$(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_compare.sv \
	$(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_count_leading_ones.sv \
	$(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_count_leading_zeros.sv \
	$(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_divide.sv \
	$(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_multiply.sv \
	$(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_shift_rotate.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/full_add.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/half_add.sv \
	$(IADTM_IP)/units/cpu/mips32_1/instruction_decoder/hdl/instruction_decoder.sv \
	$(IADTM_IP)/units/cpu/mips32_1/instruction_memory/hdl/instruction_memory.sv \
	$(IADTM_IP)/units/cpu/mips32_1/hdl/mips32_1_ejtag.sv \
	$(IADTM_IP)/units/cpu/mips32_1/hdl/mips32_1.sv \
	$(IADTM_IP)/units/cpu/mips32_1/memory_management_unit/hdl/memory_management_unit.sv \
	$(IADTM_IP)/units/cpu/mips32_1/memory_management_unit/hdl/memory_management_unit_r3000.sv \
	$(IADTM_IP)/units/math/floating_point/add_subtract/hdl/floating_point_add_subtract.sv \
	$(IADTM_IP)/units/math/floating_point/compare/hdl/floating_point_compare.sv \
	$(IADTM_IP)/units/math/floating_point/divide/hdl/floating_point_divide.sv \
	$(IADTM_IP)/units/math/floating_point/multiply/hdl/floating_point_multiply.sv \
	$(IADTM_IP)/units/math/floating_point/hdl/floating_point.sv \
	$(IADTM_IP)/units/math/fixed_point/multiply/hdl/multiply.sv \
	$(IADTM_IP)/units/math/fixed_point/multiply/hdl/behavioral_multiply.sv \
	$(IADTM_IP)/units/cpu/mips32_1/program_counter/hdl/program_counter.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/reduced_full_add.sv \
	$(IADTM_IP)/units/cpu/mips32_1/registers/hdl/registers.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/ripple_carry_add.sv \
	$(IADTM_IP)/units/math/fixed_point/shift_rotate/hdl/shift_rotate.sv \
	$(IADTM_IP)/units/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0_hdl_pkg.sv \
	$(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_hdl_pkg.sv \
	$(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1_hdl_pkg.sv \
	$(IADTM_IP)/units/math/fixed_point/add/hdl/carry_look_ahead_generator.sv

BOARD_IP_SOURCES := \
	$(BOARD_ROOT)/ip/ch7301c/hdl/ch7301c_init.sv \
	$(BOARD_ROOT)/ip/ch7301c/hdl/ch7301c_video_if.sv \
	$(BOARD_ROOT)/ip/ch7301c/hdl/ch7301c_dvi_tx.sv

SOURCES := $(wildcard $(BOARD_ROOT)/hdl/*.sv) $(IADTM_IP_SOURCES) $(BOARD_IP_SOURCES)

# Xilinx's Endpoint Block Plus for PCI Express v1.13 (the x1 top,
# endpoint_blk_plus_v1_13x1), read in place from the ISE install's EDK
# block_plus_v1_13_a pcore (v1.12's credit-calibration ROMs have no reset): Xilinx-
# licensed source, not copied into the
# repository. These are Verilog-2001 and go to XST directly, not through sv2v
# (hdl/ml505_pcie.sv instantiates the x1 top). The order is the pcore's .pao.
# scripts/pcie_blk_fix.py copies them to build/pcie_blk and fixes the x1 top's
# TXBUFFCTRL typo (the GTP's TX pre-driver swing was tied to 0).
PCIE_BLK_XILINX := $(XILINX_ISE_HOME)/../EDK/hw/XilinxProcessorIPLib/pcores/block_plus_v1_13_a/hdl/verilog
PCIE_BLK_DIR := $(BUILD_DIR)/pcie_blk
PCIE_BLK_STAMP := $(PCIE_BLK_DIR)/.fixed
PCIE_BLK_FILES := use_newinterrupt cfg_wr_enable pcie_blk_if pcie_blk_ll pcie_blk_ll_tx pcie_blk_ll_tx_arb \
	pcie_blk_plus_ll_tx pcie_blk_plus_ll_rx tlm_rx_data_snk tlm_rx_data_snk_mal \
	tlm_rx_data_snk_bar tlm_rx_data_snk_pwr_mgmt cmm_decoder pcie_blk_ll_oqbqfifo \
	pcie_blk_ll_arb pcie_blk_ll_credit pcie_blk_cf pcie_blk_cf_mgmt \
	pcie_blk_cf_err pcie_blk_cf_pwr pcie_blk_cf_arb cmm_errman_cnt_en cmm_errman_cnt_nfl_en \
	cmm_errman_cor cmm_errman_cpl cmm_errman_ftl cmm_errman_nfl cmm_errman_ram4x26 \
	cmm_errman_ram8x26 cmm_intr pcie_soft_int bram_common pcie_clocking tx_sync_gtx \
	tx_sync_gtp pcie_gtx_wrapper pcie_gt_wrapper pcie_gt_wrapper_top pcie_mim_wrapper \
	pcie_reset_logic pcie_top prod_fixes sync_fifo extend_clk pcie_ep endpoint_blk_plus_v1_13x1
PCIE_BLK_SOURCES := $(addprefix $(PCIE_BLK_DIR)/,$(addsuffix .v,$(PCIE_BLK_FILES)))
TOP_MODULE := fpga_top

BUILD_V := $(BUILD_DIR)/ml505.v
# BUG-090: XST 14.7 can no longer synthesize the CPU (it runs out of memory in the
# MIPS16e expander and rejects sv2v's CP0 and MMU code), so scripts/split_cpu.py
# splits ml505.v: Yosys builds mips32_1x1 into an EDIF netlist, XST builds the rest
# with mips32_1x1 as a black box, and ngdbuild joins them (-sd build).
YOSYS ?= /NAS/tools/openroad/tools/install/yosys/bin/yosys
BUILD_XST_V := $(BUILD_DIR)/ml505_xst.v
CPU_V := $(BUILD_DIR)/mips32_1x1.v
CPU_YS := $(BUILD_DIR)/mips32_1x1.ys
CPU_EDF := $(BUILD_DIR)/mips32_1x1.edf
BUILD_NGC := $(BUILD_DIR)/ml505.ngc
BUILD_NGD := $(BUILD_DIR)/ml505.ngd
MAP_NCD := $(BUILD_DIR)/ml505_map.ncd
PAR_NCD := $(BUILD_DIR)/ml505.ncd
PCF := $(BUILD_DIR)/ml505.pcf
BIT := $(BUILD_DIR)/ml505.bit

# Boot ROM image: XST reads sw/boot_rom.hex ($readmemh in ml505_boot_rom), so the
# netlist depends on the firmware sources.
FIRMWARE     := $(BOARD_ROOT)/sw/boot_rom.hex
FIRMWARE_SRC := $(wildcard $(BOARD_ROOT)/sw/src/*) $(wildcard $(BOARD_ROOT)/sw/startup/*) \
                $(BOARD_ROOT)/sw/linker.ld $(BOARD_ROOT)/sw/Makefile

IMPACT := $(ISE_BIN)/impact
OPENOCD := /NAS/tools/oss-cad-suite/bin/openocd

.PHONY: all verilog synth bit timing program program-hs2 firmware clean tool-check display ejtag_check netlist_check

all: bit

tool-check:
	@test -x $(SV2V) || { echo "Missing sv2v: $(SV2V)" >&2; exit 1; }
	@test "$$($(SV2V) --numeric-version)" = "0.0.13" || { echo "sv2v v0.0.13 is required" >&2; exit 1; }
	@test -x $(ISE_BIN)/xst || { echo "Missing Xilinx ISE: $(ISE_BIN)/xst" >&2; exit 1; }
	@test -x $(IMPACT) || { echo "Missing Xilinx iMPACT: $(IMPACT)" >&2; exit 1; }

display: tool-check
	@echo "ISE_BIN: $(ISE_BIN)"
	@echo "PART: $(PART)"

verilog: $(BUILD_V)

synth: $(BUILD_NGC)

bit: $(BIT)

$(BUILD_V): $(SOURCES) Makefile | tool-check
	mkdir -p $(BUILD_DIR)
	$(SV2V) -D SYNTHESIS -D XILINX_ISE --top $(TOP_MODULE) -w $@ $(SOURCES)
	# XST 14.7's HDL compiler rejects "cannot reference variable from
	# automatic task/function" for ANY function (user-defined, or sv2v's own
	# auto-generated width-cast helpers) called on the RHS of a nonblocking
	# assignment. sv2v always emits `function automatic`; strip the keyword
	# post-generation rather than eliminating every SystemVerilog function
	# call and width-cast across the design (functions still work fine as
	# plain, non-reentrant Verilog-2001 functions here - none of them recurse
	# or are called concurrently within the same time step).
	sed -i 's/function automatic /function /g' $@

firmware: $(FIRMWARE)

$(FIRMWARE): $(FIRMWARE_SRC)
	$(MAKE) -C $(BOARD_ROOT)/sw all

$(PCIE_BLK_STAMP): $(BOARD_ROOT)/scripts/pcie_blk_fix.py
	python3 $(BOARD_ROOT)/scripts/pcie_blk_fix.py $(PCIE_BLK_XILINX) $(PCIE_BLK_DIR)
	touch $@

$(BUILD_XST_V): $(BUILD_V) $(BOARD_ROOT)/scripts/split_cpu.py
	python3 $(BOARD_ROOT)/scripts/split_cpu.py $(BUILD_V) $(BUILD_XST_V) $(CPU_V) $(CPU_YS)

$(CPU_V) $(CPU_YS): $(BUILD_XST_V)

# About 90 s and 600 MB.
$(CPU_EDF): $(CPU_V) $(CPU_YS)
	@test -x $(YOSYS) || { echo "Missing Yosys: $(YOSYS)" >&2; exit 1; }
	cd $(BUILD_DIR) && $(YOSYS) -q -l mips32_1x1_yosys.log mips32_1x1.ys

$(BUILD_NGC): $(BUILD_XST_V) $(CPU_EDF) $(BOARD_ROOT)/ml505.xst $(FIRMWARE) $(PCIE_BLK_STAMP)
	printf 'verilog work "%s"\n' $(PCIE_BLK_SOURCES) > $(BUILD_DIR)/ml505.prj
	printf 'verilog work "build/ml505_xst.v"\n' >> $(BUILD_DIR)/ml505.prj
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/xst -ifn ml505.xst -ofn build/ml505.syr

$(BUILD_NGD): $(BUILD_NGC) $(CPU_EDF) $(BOARD_ROOT)/ml505.ucf
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/ngdbuild -p $(PART) -dd build -sd build -uc ml505.ucf build/ml505.ngc build/ml505.ngd

# Placer seed (map's cost table, 1-100; map's own default is 1). The chip is 97% full, and
# the seed alone moves the system clock's shortest period by more than 1 ns, differently for
# each netlist: try others (make timing MAP_SEED=3) when a change to the design misses 40 ns.
MAP_SEED ?= 2

$(MAP_NCD): $(BUILD_NGD)
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/map -w -pr b -t $(MAP_SEED) -p $(PART) -o build/ml505_map.ncd build/ml505.ngd build/ml505.pcf

$(PAR_NCD): $(MAP_NCD)
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/par -w build/ml505_map.ncd build/ml505.ncd build/ml505.pcf

timing: $(PAR_NCD)
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/trce -v 10 -o build/ml505.twr build/ml505.ncd build/ml505.pcf

$(BIT): $(PAR_NCD)
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/trce -v 10 -o build/ml505.twr build/ml505.ncd build/ml505.pcf
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/bitgen -w build/ml505.ncd build/ml505.bit

# ML505 uses a standard Xilinx JTAG cable (Platform Cable USB / Parallel
# Cable IV), not a Digilent USB-JTAG chip, so iMPACT can talk to it directly
# (unlike the Basys2 board in this repo, which needs Digilent's djtgcfg).
program: $(BIT)
	cd $(BOARD_ROOT) && $(ISE_ENV) $(IMPACT) -batch program.cmd

# Load the FPGA through a Digilent JTAG-HS2 with OpenOCD (iMPACT cannot drive
# it). ml505_openocd.cfg declares the board's five-device chain.
program-hs2: $(BIT)
	cd $(BOARD_ROOT) && $(OPENOCD) -f ml505_openocd.cfg \
		-c "init; pld load xc5v.pld build/ml505.bit; shutdown"

# The EJTAG tunnel in Verilator (FEAT-086): OpenOCD -> host/ejtag_bridge.py -> the USER3
# register (ml505_ejtag_tunnel, through a BSCAN_VIRTEX5 model) -> mips32_1x1's TAP, with
# the core's OpenOCD checks (mips32_1 hvl/ocd/ocd_check.tcl). Needs OpenOCD (OPENOCD_SIM=...).
# EJTAG_HALF sets the tunnel's TCK half period in core clocks (24, as in fpga_top).
include $(IADTM_IP)/units/cpu/mips32_1x1/inc/mips32_1x1_filelist.mk
EJTAG_TB       := ml505_ejtag_tunnel_tb
EJTAG_HALF     ?= 24
EJTAG_RUN_DIR  ?= $(BUILD_DIR)
EJTAG_TB_DIR   := $(EJTAG_RUN_DIR)/obj_dir_$(EJTAG_TB)_h$(EJTAG_HALF)
EJTAG_TB_FILES := $(BOARD_ROOT)/hvl/bscan_virtex5_model.sv $(BOARD_ROOT)/hdl/ml505_ejtag_tunnel.sv \
                  $(BOARD_ROOT)/hvl/$(EJTAG_TB).sv $(BOARD_ROOT)/hvl/scan_server.cpp
OPENOCD_SIM    ?= /NAS/tools/openocd/0.12.0/bin/openocd

ejtag_check:
	mkdir -p $(EJTAG_RUN_DIR)
	$(VERILATOR) --binary --sv --timing -j 8 --top-module $(EJTAG_TB) -GHALF=$(EJTAG_HALF) -Wno-fatal -Wno-TIMESCALEMOD \
		-Wno-MULTITOP $(addprefix -I,$(call uniq,$(ALL_VERILOG_INCLUDE))) --Mdir $(EJTAG_TB_DIR) \
		-o V$(EJTAG_TB) $(call uniq,$(ALL_VERILOG_HDL_FILES)) $(EJTAG_TB_FILES)
	cd $(EJTAG_RUN_DIR) && $(BOARD_ROOT)/hvl/run_ejtag_check.sh $(EJTAG_TB_DIR)/V$(EJTAG_TB) $(OPENOCD_SIM)

# Yosys's netlist of the CPU against the source it was made from (BUG-090): both run
# hvl/ml505_cpu_netlist_tb.sv, the netlist with Yosys's Xilinx cell models and ISE's DSP48E
# (its glbl.GSR tied low), and their bus logs must match cycle for cycle at each TCK rate
# of NETLIST_HALF (core clocks per half period). A few minutes, most of it the build.
NETLIST_TB     := ml505_cpu_netlist_tb
NETLIST_DIR    ?= $(BUILD_DIR)/netlist_check
NETLIST_HALF   ?= 8 12 24
YOSYS_CELLS    ?= $(abspath $(dir $(YOSYS))/../share/yosys/xilinx/cells_sim.v)
DSP48E_MODEL   ?= $(abspath $(ISE_BIN)/../../verilog/src/unisims/DSP48E.v)
NETLIST_VFLAGS := --binary --sv --timing -j 4 --top-module $(NETLIST_TB) -Wno-fatal -Wno-lint -Wno-style \
                  -Wno-TIMESCALEMOD -Wno-MULTITOP -o sim

netlist_check: $(CPU_V) $(CPU_YS)
	mkdir -p $(NETLIST_DIR)
	sed -e 's#mips32_1x1\.v$$#$(abspath $(CPU_V))#' -e 's#^write_edif.*#write_verilog -noattr netlist.v#' $(CPU_YS) > $(NETLIST_DIR)/netlist.ys
	sed "s/tri0 *GSR *= *glbl\.GSR;/wire GSR = 1'b0;/" $(DSP48E_MODEL) > $(NETLIST_DIR)/DSP48E.v
	cd $(NETLIST_DIR) && $(YOSYS) -q -l netlist_yosys.log netlist.ys > netlist_yosys.out 2>&1
	cd $(NETLIST_DIR) && $(VERILATOR) $(NETLIST_VFLAGS) --Mdir obj_rtl $(abspath $(CPU_V)) $(BOARD_ROOT)/hvl/$(NETLIST_TB).sv > obj_rtl.log 2>&1
	cd $(NETLIST_DIR) && $(VERILATOR) $(NETLIST_VFLAGS) --Mdir obj_net -DNETLIST netlist.v $(YOSYS_CELLS) DSP48E.v \
		$(BOARD_ROOT)/hvl/$(NETLIST_TB).sv > obj_net.log 2>&1
	cd $(NETLIST_DIR) && set -e; for h in $(NETLIST_HALF); do for v in rtl net; do \
		mkdir -p $$v.$$h; (cd $$v.$$h && ../obj_$$v/sim +half=$$h > sim.log); \
		echo "$$v: $$(grep '^half' $$v.$$h/sim.log)"; grep -q '^\[PASS\]' $$v.$$h/sim.log; done; \
		cmp rtl.$$h/bus.log net.$$h/bus.log; echo "half $$h: $$(wc -l < rtl.$$h/bus.log) bus events identical"; done

# Board bench in Verilator (VER-068): hvl/ml505_board_tb.sv runs fpga_top, built from the
# same sources as the bitstream, with stand-ins for the Virtex-5 primitives, the JTAG user
# registers and the Endpoint Block Plus (which also plays the root port), and models of
# the ZBT SRAM, the DDR2 SODIMM (../../hvl) and the CH7301C. The boot ROM gets the bench's
# CPU program (hvl/ml505_bench_rom.hex, copied to sw/boot_rom.hex in the run directory),
# so neither the MIPS toolchain nor the Xilinx core is needed. XILINX_ISE is defined as for
# the bitstream (the CPU's ISE variants); SYNTHESIS is not, so the CPU's simulation checks
# stay on. Packages go first (older Verilator releases need them before their users).
# BOARD_TB_ARGS takes
# +OPS=n (random operations per memory) and +SEED=n.
BOARD_TB       := ml505_board_tb
BOARD_TB_DIR   ?= $(BUILD_DIR)/board_tb
BOARD_TB_ARGS  ?=
BOARD_TB_FILES := $(BOARD_ROOT)/hvl/virtex5_prims_model.sv $(BOARD_ROOT)/hvl/bscan_virtex5_model.sv \
                  $(BOARD_ROOT)/hvl/pcie_blk_plus_model.sv $(BOARD_ROOT)/hvl/zbt_pipelined_sram_model.sv \
                  $(IADTM_ROOT)/iadtm_fpga/hvl/ddr2_sodimm_model.sv \
                  $(IADTM_IP)/units/peripheral/i2c/hdl/i2c_slave.sv \
                  $(BOARD_ROOT)/hvl/$(BOARD_TB).sv

board_check: SHELL := /bin/bash
board_check:
	@test -n "$(VERILATOR)" || { echo "Missing Verilator (VERILATOR_HOME=$(VERILATOR_HOME))" >&2; exit 1; }
	mkdir -p $(BOARD_TB_DIR)/sw
	cp $(BOARD_ROOT)/hvl/ml505_bench_rom.hex $(BOARD_TB_DIR)/sw/boot_rom.hex
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(BOARD_TB) +define+XILINX_ISE \
		-Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP \
		--Mdir $(BOARD_TB_DIR)/obj -o V$(BOARD_TB) $(filter %_pkg.sv,$(SOURCES)) \
		$(filter-out %_pkg.sv,$(SOURCES)) $(BOARD_TB_FILES) \
		> $(BOARD_TB_DIR)/build.log 2>&1 || { tail -40 $(BOARD_TB_DIR)/build.log; exit 1; }
	cd $(BOARD_TB_DIR) && set -o pipefail && ./obj/V$(BOARD_TB) $(BOARD_TB_ARGS) | tee board_check.log
	@grep -q 'SIMULATION PASS' $(BOARD_TB_DIR)/board_check.log && \
	 ! grep -qE '^\[(FAIL|TIMEOUT)\]' $(BOARD_TB_DIR)/board_check.log

# `make verilator_all` runs the board bench (VER-059's hook: no TOPS here).
VERILATOR_ALL_TARGETS := board_check
verilator_all: $(VERILATOR_ALL_TARGETS)
.PHONY: board_check

clean:
	rm -rf $(BUILD_DIR)
	$(MAKE) -C $(BOARD_ROOT)/sw clean
