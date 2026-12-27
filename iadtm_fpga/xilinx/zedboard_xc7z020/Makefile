# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Avnet/Digilent ZedBoard (Zynq-7000 XC7Z020-1CLG484C): PL board shell, Vivado
# non-project flow: tcl/ scripts and one XDC, with the image at the board root, as in ../ml505_xc5vlx50t. Vivado runs inside build/,
# so its .Xil/, logs and journals stay out of the source tree.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
BOARD_ROOT :=$(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BUILD_DIR  := $(BOARD_ROOT)/build

include ../../inc/tools.mk

# tools.mk (and the iadtm_ip tools.mk it includes) define rules of their own,
# including "all: quartus_all"; build the bitstream by default instead.
.DEFAULT_GOAL := bit

VIVADO_BIN := $(XILINX_VIVADO_HOME)/bin/vivado
VIVADO     := $(VIVADO_BIN) -mode batch -nojournal -notrace
PART       := xc7z020clg484-1
TOP        := fpga_top
XDC        := $(BOARD_ROOT)/zedboard.xdc
HW_SERVER  ?= localhost:3121

IP_SOURCES := \
	$(IP_ROOT)/units/basic_synchronous_logic/debounce/hdl/debounce.sv \
	$(IP_ROOT)/units/display/vga/hdl/vga_syn_counters.sv

SOURCES     := $(IP_SOURCES) $(wildcard $(BOARD_ROOT)/hdl/*.sv)
SOURCES_TCL := $(BUILD_DIR)/sources.tcl
SYNTH_DCP   := $(BUILD_DIR)/post_synth.dcp
BIT         := $(BUILD_DIR)/zedboard.bit

# Verilator bench (hvl/fpga_top_tb.sv): the clock/reset module falls back to its
# behavioural MMCM model because XILINX_VIVADO is not defined here.
TB_TOP      := fpga_top_tb
TB_SOURCES  := $(SOURCES) $(BOARD_ROOT)/hvl/$(TB_TOP).sv
TB_OBJ_DIR  := $(BUILD_DIR)/obj_$(TB_TOP)
TB_LOG      := $(BUILD_DIR)/$(TB_TOP)_verilator_sim.log

.PHONY: tool-check display verilog synth bit timing program sd_check save_check \
	verilator_lint verilator_smoke clean

tool-check:
	@test -x $(VIVADO_BIN) || { echo "Missing Xilinx Vivado: $(VIVADO_BIN)" >&2; exit 1; }

display: tool-check
	@echo "VIVADO_BIN: $(VIVADO_BIN)"
	@echo "PART:       $(PART)"
	@echo "TOP:        $(TOP)"
	@echo "XDC:        $(XDC)"

$(SOURCES_TCL): $(SOURCES) Makefile
	mkdir -p $(BUILD_DIR)
	printf 'set SOURCES {\n' > $@
	for f in $(SOURCES); do printf '  %s\n' "$$f" >> $@; done
	printf '}\n' >> $@

verilog: $(SOURCES_TCL) | tool-check
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_lint.log -source $(BOARD_ROOT)/tcl/lint.tcl \
		-tclargs $(SOURCES_TCL) $(TOP) $(PART)

synth: $(SYNTH_DCP)

$(SYNTH_DCP): $(SOURCES_TCL) $(XDC) $(BOARD_ROOT)/tcl/synth.tcl | tool-check
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_synth.log -source $(BOARD_ROOT)/tcl/synth.tcl \
		-tclargs $(SOURCES_TCL) $(XDC) $(PART) $(TOP)

bit: $(BIT)

$(BIT): $(SYNTH_DCP) $(BOARD_ROOT)/tcl/impl.tcl
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_impl.log -source $(BOARD_ROOT)/tcl/impl.tcl \
		-tclargs $(SYNTH_DCP) $(BIT)

# Print the timing summary of the last routed design.
timing: $(BIT)
	@grep -A 12 "Design Timing Summary" $(BUILD_DIR)/post_route_timing.rpt

program: $(BIT)
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_program.log -source $(BOARD_ROOT)/tcl/program.tcl \
		-tclargs $(BIT) $(HW_SERVER)

verilator_lint:
	mkdir -p $(BUILD_DIR)
	$(VERILATOR) --lint-only -Wall -Wno-fatal --timing -sv \
		--top-module $(TB_TOP) $(TB_SOURCES) 2>&1 | tee $(BUILD_DIR)/$(TB_TOP)_verilator_lint.log

verilator_smoke:
	mkdir -p $(BUILD_DIR)
	$(VERILATOR) --binary --timing -sv -Wno-fatal -j 4 \
		--top-module $(TB_TOP) --Mdir $(TB_OBJ_DIR) $(TB_SOURCES)
	set -o pipefail; $(TB_OBJ_DIR)/V$(TB_TOP) | tee $(TB_LOG)
	@grep -q '^PASS' $(TB_LOG)

# The shared SD loader (hdl/zedboard_sd_loader.sv) and DDR writer against a modelled card:
# three random files on an SDHC card and on a v1 card, a card for another console, an
# ordinary card (no marker) and no card; and the first two with MISO 30 and 50 ns late
# after SCLK falls (BUG-101; at 100 MHz and HALF_FAST 4 a sample at SCLK's rise allowed
# about 20). Then cards the last bitstream left inside a block (BUG-100, +MIDBLOCK=n: n
# bytes still to come, 514 at most), and cards that want 74 deselected clocks between the
# loader's flush and CMD0 (+CMD0_CLKS), which the flush of CHANGELOG 6.72 did not give.
SD_SIM := $(BUILD_DIR)/sd_sim
sd_check:
	mkdir -p $(SD_SIM)
	$(VERILATOR) --binary --timing -sv -Wno-fatal -Wno-TIMESCALEMOD -j 2 --top-module zedboard_sd_loader_tb \
		--Mdir $(SD_SIM)/obj_dir -o sim $(BOARD_ROOT)/hdl/zedboard_sd_loader.sv \
		$(BOARD_ROOT)/hdl/zedboard_ddr_writer.sv $(BOARD_ROOT)/hvl/zedboard_sd_card_model.sv \
		$(BOARD_ROOT)/hvl/zedboard_sd_loader_tb.sv > $(SD_SIM)/build.log 2>&1 || { grep -m10 %Error $(SD_SIM)/build.log; exit 1; }
	head -c 70000 /dev/urandom > $(SD_SIM)/a.bin
	head -c 512 /dev/urandom > $(SD_SIM)/b.bin
	head -c 3000 /dev/urandom > $(SD_SIM)/c.bin
	printf '%s %s\n' $(SD_SIM)/a.bin 10000000 $(SD_SIM)/b.bin 10400000 $(SD_SIM)/c.bin 1600A000 > $(SD_SIM)/files.txt
	python3 $(BOARD_ROOT)/sw/zedboard_sd_image.py $(SD_SIM)/ok.img TESTTAG \
		$(SD_SIM)/a.bin@0x10000000 $(SD_SIM)/b.bin@0x10400000 $(SD_SIM)/c.bin@0x1600A000
	python3 $(BOARD_ROOT)/sw/zedboard_sd_image.py $(SD_SIM)/wrong.img OTHER $(SD_SIM)/b.bin@0x10400000
	head -c 4096 /dev/zero > $(SD_SIM)/blank.img
	cd $(SD_SIM) && ./obj_dir/sim +SD=ok.img +FILES=files.txt +EXPECT=loaded
	cd $(SD_SIM) && ./obj_dir/sim +SD=ok.img +FILES=files.txt +EXPECT=loaded +sd_v1
	cd $(SD_SIM) && ./obj_dir/sim +SD=ok.img +FILES=files.txt +EXPECT=loaded +MISO_DLY=30
	cd $(SD_SIM) && ./obj_dir/sim +SD=ok.img +FILES=files.txt +EXPECT=loaded +MISO_DLY=50 +sd_v1
	cd $(SD_SIM) && { for n in 1 2 37 513 514; do echo "+MIDBLOCK=$$n"; echo "+MIDBLOCK=$$n +sd_v1"; done; \
		echo "+CMD0_CLKS=74"; echo "+CMD0_CLKS=74 +MIDBLOCK=514 +sd_v1"; } | \
		xargs -P 4 -I{} sh -c './obj_dir/sim +SD=ok.img +FILES=files.txt +EXPECT=loaded {}'
	head -c 300000 /dev/urandom > $(SD_SIM)/d.bin
	python3 $(BOARD_ROOT)/sw/zedboard_sd_image.py $(SD_SIM)/after.img TESTTAG \
		$(SD_SIM)/a.bin@0x10000000 $(SD_SIM)/b.bin@0x10400000 $(SD_SIM)/c.bin@0x1600A000 \
		--after $(SD_SIM)/d.bin
	cd $(SD_SIM) && ./obj_dir/sim +SD=after.img +FILES=files.txt +EXPECT=loaded +NEXT_BLK=145
	cd $(SD_SIM) && ./obj_dir/sim +SD=wrong.img +EXPECT=wrong
	cd $(SD_SIM) && ./obj_dir/sim +SD=blank.img +EXPECT=none
	cd $(SD_SIM) && ./obj_dir/sim +EXPECT=nocard

# The save on the card (hdl/zedboard_sd_save.sv, zedboard_sd_saver.sv) with the loader: a
# file and a 3000-byte save (6 blocks) on an SDHC card, on a v1 card, and on a card that
# refuses every write; a raw part after the image must stay as it was
SAVE_SIM := $(BUILD_DIR)/save_sim
save_check:
	mkdir -p $(SAVE_SIM)
	$(VERILATOR) --binary --timing -sv -Wno-fatal -Wno-TIMESCALEMOD -j 2 --top-module zedboard_sd_save_tb \
		--Mdir $(SAVE_SIM)/obj_dir -o sim $(BOARD_ROOT)/hdl/zedboard_sd_loader.sv \
		$(BOARD_ROOT)/hdl/zedboard_sd_save.sv $(BOARD_ROOT)/hdl/zedboard_sd_saver.sv \
		$(BOARD_ROOT)/hvl/zedboard_sd_card_model.sv \
		$(BOARD_ROOT)/hvl/zedboard_sd_save_tb.sv > $(SAVE_SIM)/build.log 2>&1 || { grep -m10 %Error $(SAVE_SIM)/build.log; exit 1; }
	head -c 20000 /dev/urandom > $(SAVE_SIM)/a.bin
	head -c 3000 /dev/urandom > $(SAVE_SIM)/save.bin
	head -c 5000 /dev/urandom > $(SAVE_SIM)/d.bin
	python3 $(BOARD_ROOT)/sw/zedboard_sd_image.py $(SAVE_SIM)/ok.img TESTTAG \
		$(SAVE_SIM)/a.bin@0x10000000 $(SAVE_SIM)/save.bin@0x10700000 --after $(SAVE_SIM)/d.bin
	cd $(SAVE_SIM) && ./obj_dir/sim +SD=ok.img +FILE=a.bin +SAVE=save.bin +NBLK=6
	cd $(SAVE_SIM) && ./obj_dir/sim +SD=ok.img +FILE=a.bin +SAVE=save.bin +NBLK=6 +sd_v1
	cd $(SAVE_SIM) && ./obj_dir/sim +SD=ok.img +FILE=a.bin +SAVE=save.bin +NBLK=6 +SD_WRERR

clean:
	rm -rf $(BUILD_DIR)
