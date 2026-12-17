# Author: Kyle D. Gilsdorf
TARGET ?= blink
# sms/nes/tg16/io_demo are sized for an XC3S250E; this board's actual FPGA is
# an XC3S100E (confirmed via djtgcfg JTAG IDCODE 0x01c10093), which is too
# small to fit any of them. Left in place, commented out, in case a real
# XC3S250E board is used later.
# TARGETS := sms nes tg16 io_demo
TARGETS := blink seg7

BOARD_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
IP_ROOT := $(IADTM_ROOT)/iadtm_ip
TARGET_ROOT := $(BOARD_ROOT)/$(TARGET)
BUILD_DIR := $(TARGET_ROOT)/build

include ../../inc/tools.mk

SV2V    := $(SV2V_HOME)/bin/sv2v
ISE_BIN := $(XILINX_ISE_HOME)/bin/lin64
ISE_ENV := env -u LD_LIBRARY_PATH XILINX=$(XILINX_ISE_HOME)
# Confirmed via djtgcfg JTAG IDCODE 0x01c10093 that this board is an XC3S100E,
# not the XC3S250E this directory was originally created for.
PART    := xc3s100e-4-cp132

# Xilinx iMPACT can't talk to the Basys2's Digilent USB-JTAG interface on this
# host (no windrvr6/Digilent plugin), so programming goes through Digilent's
# own djtgcfg (Adept Runtime + Utilities, installed natively on this host).
DJTGCFG ?= djtgcfg

MEMORY_TDP := $(IP_ROOT)/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv
VGA_COUNTERS := $(IP_ROOT)/units/display/vga/hdl/vga_syn_counters.sv

# Too large for the confirmed XC3S100E; kept for a future XC3S250E board.
# SMS_SOURCES := \
# 	$(IP_ROOT)/units/cpu/zil_z80/hdl/z80_pkg.sv \
# 	$(wildcard $(IP_ROOT)/units/cpu/zil_z80/hdl/*.sv) \
# 	$(MEMORY_TDP) $(VGA_COUNTERS) \
# 	$(wildcard $(BOARD_ROOT)/sms/hdl/*.sv)
#
# TG16_SOURCES := \
# 	$(wildcard $(IP_ROOT)/units/cpu/huc_6280/hdl/*.sv) \
# 	$(IP_ROOT)/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv \
# 	$(MEMORY_TDP) $(VGA_COUNTERS) \
# 	$(wildcard $(BOARD_ROOT)/tg16/hdl/*.sv)
#
# NES_SOURCES := \
# 	$(wildcard $(IP_ROOT)/units/cpu/mos_6502/hdl/*.sv) \
# 	$(wildcard $(IP_ROOT)/units/math/fixed_point/hdl/*.sv) \
# 	$(wildcard $(IP_ROOT)/units/math/fixed_point/add/hdl/*.sv) \
# 	$(wildcard $(IP_ROOT)/units/math/fixed_point/shift_rotate/hdl/*.sv) \
# 	$(wildcard $(IP_ROOT)/units/consoles/nes/hdl/*.sv) \
# 	$(wildcard $(BOARD_ROOT)/nes/hdl/*.sv)
#
# # Board I/O demo: mos_6502 as APB master + 7-segment display, PS/2, and VGA peripherals.
# IO_DEMO_SOURCES := \
# 	$(IP_ROOT)/units/math/hdl/math_common_pkg.sv \
# 	$(wildcard $(IP_ROOT)/units/cpu/mos_6502/hdl/*.sv) \
# 	$(wildcard $(IP_ROOT)/units/math/fixed_point/hdl/*.sv) \
# 	$(wildcard $(IP_ROOT)/units/math/fixed_point/add/hdl/*.sv) \
# 	$(wildcard $(IP_ROOT)/units/math/fixed_point/shift_rotate/hdl/*.sv) \
# 	$(IP_ROOT)/units/display/seven_segment/hdl/seven_segment.sv \
# 	$(IP_ROOT)/units/apb/apb_seven_segment/hdl/apb_seven_segment.sv \
# 	$(IP_ROOT)/units/apb/apb_ps2_controller/hdl/apb_ps2_controller.sv \
# 	$(wildcard $(IP_ROOT)/units/display/vga/hdl/*.sv) \
# 	$(IP_ROOT)/units/apb/apb_vga/hdl/apb_vga.sv \
# 	$(IP_ROOT)/units/apb/apb_io_decoder/hdl/apb_io_decoder.sv \
# 	$(BOARD_ROOT)/hdl/fpga_top.sv

# Minimal bring-up design: proves the board can be programmed at all.
BLINK_SOURCES := \
	$(BOARD_ROOT)/hdl/blink_top.sv

# seven_segment unit test: switches and a counter in hex on the four digits.
SEG7_SOURCES := \
	$(IP_ROOT)/units/display/seven_segment/hdl/seven_segment.sv \
	$(BOARD_ROOT)/hdl/seg7_top.sv

SOURCES := $($(shell printf '%s' $(TARGET) | tr '[:lower:]' '[:upper:]')_SOURCES)
TG16_DEFINES := -D XILINX_DUAL_PORT_RAM
TARGET_DEFINES := $($(shell printf '%s' $(TARGET) | tr '[:lower:]' '[:upper:]')_DEFINES)

# io_demo's top module is fpga_top (not basys2_top) and uses its own XST script
# (same options, different -top); blink is the only target that currently fits.
ifeq ($(TARGET),io_demo)
TOP_MODULE := fpga_top
XST_FILE := basys2_io_demo.xst
UCF_FILE := basys2.ucf
else ifeq ($(TARGET),blink)
TOP_MODULE := blink_top
XST_FILE := basys2_blink.xst
UCF_FILE := basys2_blink.ucf
else ifeq ($(TARGET),seg7)
TOP_MODULE := seg7_top
XST_FILE := basys2_seg7.xst
UCF_FILE := basys2_seg7.ucf
else
TOP_MODULE := basys2_top
XST_FILE := basys2.xst
UCF_FILE := basys2.ucf
endif
BUILD_V := $(BUILD_DIR)/basys2.v
BUILD_NGC := $(BUILD_DIR)/basys2.ngc
BUILD_NGD := $(BUILD_DIR)/basys2.ngd
MAP_NCD := $(BUILD_DIR)/basys2_map.ncd
PAR_NCD := $(BUILD_DIR)/basys2.ncd
PCF := $(BUILD_DIR)/basys2.pcf
BIT := $(BUILD_DIR)/basys2.bit

ifeq ($(filter $(TARGET),$(TARGETS)),)
$(error TARGET must be one of: $(TARGETS))
endif

.PHONY: all verilog synth bit timing program clean tool-check $(addsuffix -verilog,$(TARGETS)) $(addsuffix -bit,$(TARGETS)) $(addsuffix -program,$(TARGETS))





timing: $(PAR_NCD)
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/trce -v 10 -o build/basys2.twr build/basys2.ncd build/basys2.pcf

tool-check:
	@test -x $(SV2V) || { echo "Missing sv2v: $(SV2V)" >&2; exit 1; }
	@test "$$($(SV2V) --numeric-version)" = "0.0.13" || { echo "sv2v v0.0.13 is required" >&2; exit 1; }
	@test -x $(ISE_BIN)/xst || { echo "Missing Xilinx ISE: $(ISE_BIN)/xst" >&2; exit 1; }

display: tool-check
	@echo "ISE_BIN: $(ISE_BIN)"
	@echo "PART: $(PART)"

all: bit

verilog: $(BUILD_V)

synth: $(BUILD_NGC)

bit: $(BIT)

$(BUILD_V): $(SOURCES) Makefile | tool-check
	mkdir -p $(BUILD_DIR)
	$(SV2V) -D SYNTHESIS -D XILINX_ISE $(TARGET_DEFINES) --top $(TOP_MODULE) -w $@ $(SOURCES)

$(BUILD_NGC): $(BUILD_V) $(BOARD_ROOT)/$(XST_FILE)
	printf 'verilog work "build/basys2.v"\n' > $(BUILD_DIR)/basys2.prj
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/xst -ifn ../$(XST_FILE) -ofn build/basys2.syr

$(BUILD_NGD): $(BUILD_NGC) $(BOARD_ROOT)/$(UCF_FILE)
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/ngdbuild -p $(PART) -uc ../$(UCF_FILE) build/basys2.ngc build/basys2.ngd

$(MAP_NCD): $(BUILD_NGD)
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/map -p $(PART) -o build/basys2_map.ncd build/basys2.ngd build/basys2.pcf

$(PAR_NCD): $(MAP_NCD)
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/par -w build/basys2_map.ncd build/basys2.ncd build/basys2.pcf

$(BIT): $(PAR_NCD)
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/trce -v 10 -o build/basys2.twr build/basys2.ncd build/basys2.pcf
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/bitgen -w -g StartupClk:JtagClk build/basys2.ncd build/basys2.bit

# Downloads the bitstream over JTAG (USB) to the Basys2 board via djtgcfg.
# Scan chain index 0 is the FPGA; index 1 is the XCF02S config PROM.
program: $(BIT)
	$(DJTGCFG) prog -d Basys2 -i 0 -f $(BIT)

$(addsuffix -verilog,$(TARGETS)):
	$(MAKE) TARGET=$(patsubst %-verilog,%,$@) verilog

$(addsuffix -bit,$(TARGETS)):
	$(MAKE) TARGET=$(patsubst %-bit,%,$@) bit

$(addsuffix -program,$(TARGETS)):
	$(MAKE) TARGET=$(patsubst %-program,%,$@) program

clean:
	rm -rf $(BUILD_DIR)

#----------------------------------------------------------------------------------------
# Verilator smoke benches (hvl/): `make verilator_all` builds and runs one bench per
# target, using the verilator_* rules from iadtm_ip/inc/tools.mk.
SHELL             := /bin/bash
TOPS              := blink_top seg7_top
VERILOG_HDL_FILES := $(BLINK_SOURCES) $(SEG7_SOURCES)
VERILOG_HVL_FILES := $(BOARD_ROOT)/hvl/blink_top_tb.sv $(BOARD_ROOT)/hvl/seg7_top_tb.sv
VERILOG_INCLUDE   := $(BOARD_ROOT)/hvl
