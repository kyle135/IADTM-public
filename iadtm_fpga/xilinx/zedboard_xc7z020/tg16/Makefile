#----------------------------------------------------------------------------------------
# TurboGrafx-16 on the ZedBoard (Zynq-7000 XC7Z020, PL only), Vivado non-project flow.
#
#   make bit                    the 8 KB test card, then synthesis, place and route, bitstream
#   make bit TG16_ROM=<path>    the same with a HuCard image (.pce) of up to 384 KB built in
#   make program                load it over the J17 ("PROG") USB-JTAG port
#
# The console is iadtm_ip/units/consoles/tg16 (and the HuC6280 CPU unit). The ROM image is
# written to build/ (never committed). Vivado runs in build/.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
TG16_ROOT  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(TG16_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BUILD_DIR  := $(TG16_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO    := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
PART      := xc7z020clg484-1
TOP       := tg16_zedboard_top
XDC       := $(TG16_ROOT)/syn/tg16_zedboard.xdc
HW_SERVER ?= localhost:3121
TG16_ROM  ?=

CPU := $(IP_ROOT)/units/cpu/huc_6280/hdl
MEM := $(IP_ROOT)/units/memory
TGH := $(IP_ROOT)/units/consoles/tg16/hdl
SOURCES := \
	$(addprefix $(CPU)/, huc_6280_regs.sv huc_6280_inst.sv huc_6280_core.sv huc_6280_mmu.sv \
		huc_6280_timer.sv huc_6280_psg.sv huc_6280_gpio.sv huc6280.sv) \
	$(MEM)/simple_dual_port_memory/hdl/simple_dual_port_memory.sv \
	$(MEM)/true_dual_port_memory/hdl/true_dual_port_memory.sv \
	$(addprefix $(TGH)/, tg16_controller_port.sv tg16_cd_drive.sv tg16_cd_adpcm.sv tg16_cd.sv tg16_vdc_render.sv tg16_vdc.sv tg16_vce.sv \
		tg16_system.sv tg16.sv) \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(TG16_ROOT)/hdl/tg16_zedboard_top.sv
INCLUDES := $(BUILD_DIR)

BIT := $(BUILD_DIR)/$(TOP)/$(TOP).bit

.PHONY: rom bit program clean

rom:
	python3 $(TG16_ROOT)/sw/tg16_rom_image.py $(BUILD_DIR) $(TG16_ROM)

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
