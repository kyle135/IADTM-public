#----------------------------------------------------------------------------------------
# PS1 GPU demo on the ZedBoard (Zynq-7000 XC7Z020, PL only), Vivado non-project flow.
#
#   make sim        the ROM, then the Verilator bench: one VGA frame from the RTL, compared
#                   pixel for pixel with the reference model's picture (build/*.ppm)
#   make bit        the ROM, then synthesis, place and route, bitstream
#   make program    load it over the J17 ("PROG") USB-JTAG port
#
# The GPU is iadtm_ip/units/consoles/ps1 (ps1_gpu, ps1_vram, ps1_gpu_scanout), with no
# CPU: sw/ps1_gpu_scene.py writes the command ROM to build/ (never committed).
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
DEMO_ROOT  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(DEMO_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BUILD_DIR  := $(DEMO_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO    := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
PART      := xc7z020clg484-1
TOP       := ps1_gpu_zedboard_top
TB_TOP    := ps1_gpu_zedboard_tb
XDC       := $(DEMO_ROOT)/syn/ps1_gpu_zedboard.xdc
HW_SERVER ?= localhost:3121

PS1 := $(IP_ROOT)/units/consoles/ps1/hdl
SOURCES := \
	$(DEMO_ROOT)/../hdl/zedboard_clk_rst.sv \
	$(PS1)/ps1_vram.sv $(PS1)/ps1_gpu_scanout.sv $(PS1)/ps1_gpu.sv \
	$(DEMO_ROOT)/hdl/ps1_gpu_zedboard_top.sv
INCLUDES := $(BUILD_DIR)

BIT := $(BUILD_DIR)/$(TOP)/$(TOP).bit

.PHONY: rom sim bit program clean

rom:
	python3 $(DEMO_ROOT)/sw/ps1_gpu_scene.py $(BUILD_DIR)

sim: rom
	$(VERILATOR) --binary --timing -sv -Wno-fatal -j 4 -O2 \
		--top-module $(TB_TOP) --Mdir $(BUILD_DIR)/obj_dir -I$(BUILD_DIR) \
		$(SOURCES) $(DEMO_ROOT)/hvl/$(TB_TOP).sv
	set -o pipefail; $(BUILD_DIR)/obj_dir/V$(TB_TOP) +frame=$(BUILD_DIR)/frame.hex \
		| tee $(BUILD_DIR)/sim.log
	@grep -q '^PASS' $(BUILD_DIR)/sim.log
	python3 $(DEMO_ROOT)/sw/ps1_gpu_scene.py $(BUILD_DIR) --check $(BUILD_DIR)/frame.hex

bit: rom
	mkdir -p $(BUILD_DIR)/$(TOP)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(INCLUDES) > $(BUILD_DIR)/includes.f
	cd $(BUILD_DIR)/$(TOP) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) XILINX_VIVADO

program:
	cd $(BUILD_DIR)/$(TOP) && $(VIVADO) -source $(IP_ROOT)/tools/run_xilinx_program.tcl \
		-tclargs $(BIT) $(PART) $(HW_SERVER)

clean:
	rm -rf $(BUILD_DIR)
