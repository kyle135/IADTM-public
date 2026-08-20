TARGET ?= sms
TARGETS := sms nes tg16

BOARD_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
IP_ROOT := $(IADTM_ROOT)/iadtm_ip
TARGET_ROOT := $(BOARD_ROOT)/$(TARGET)
BUILD_DIR := $(TARGET_ROOT)/build

include ../../inc/tools.mk

SV2V    := $(SV2V_HOME)/bin/sv2v
ISE_BIN := $(XILINX_ISE_HOME)/bin/lin64
ISE_ENV := env -u LD_LIBRARY_PATH XILINX=$(XILINX_ISE_HOME)
PART    := xc3s250e-4-cp132

MEMORY_TDP := $(IP_ROOT)/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv
VGA_COUNTERS := $(IP_ROOT)/units/display/vga/hdl/vga_syn_counters.sv

SMS_SOURCES := \
	$(IP_ROOT)/units/cpu/zil_z80/hdl/z80_pkg.sv \
	$(wildcard $(IP_ROOT)/units/cpu/zil_z80/hdl/*.sv) \
	$(MEMORY_TDP) $(VGA_COUNTERS) \
	$(wildcard $(BOARD_ROOT)/sms/hdl/*.sv)

TG16_SOURCES := \
	$(wildcard $(IP_ROOT)/units/cpu/huc_6280/hdl/*.sv) \
	$(IP_ROOT)/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv \
	$(MEMORY_TDP) $(VGA_COUNTERS) \
	$(wildcard $(BOARD_ROOT)/tg16/hdl/*.sv)

NES_SOURCES := \
	$(wildcard $(IP_ROOT)/units/cpu/mos_6502/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/math/fixed_point/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/math/fixed_point/add/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/math/fixed_point/shift_rotate/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/apb/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/apb/*/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/peripheral/sdram/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/peripheral/uart/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/peripheral/i2c/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/display/vga/hdl/*.sv) \
	$(wildcard $(IP_ROOT)/units/display/seven_segment/hdl/*.sv) \
	$(wildcard $(BOARD_ROOT)/nes/hdl/*.sv)

SOURCES := $($(shell printf '%s' $(TARGET) | tr '[:lower:]' '[:upper:]')_SOURCES)
TG16_DEFINES := -D XILINX_DUAL_PORT_RAM
TARGET_DEFINES := $($(shell printf '%s' $(TARGET) | tr '[:lower:]' '[:upper:]')_DEFINES)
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

.PHONY: all verilog synth bit timing clean tool-check $(addsuffix -verilog,$(TARGETS)) $(addsuffix -bit,$(TARGETS))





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
	$(SV2V) -D SYNTHESIS -D XILINX_ISE $(TARGET_DEFINES) --top basys2_top -w $@ $(SOURCES)

$(BUILD_NGC): $(BUILD_V) $(BOARD_ROOT)/basys2.xst
	printf 'verilog work "build/basys2.v"\n' > $(BUILD_DIR)/basys2.prj
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/xst -ifn ../basys2.xst -ofn build/basys2.syr

$(BUILD_NGD): $(BUILD_NGC) $(BOARD_ROOT)/basys2.ucf
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/ngdbuild -p $(PART) -uc ../basys2.ucf build/basys2.ngc build/basys2.ngd

$(MAP_NCD): $(BUILD_NGD)
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/map -p $(PART) -o build/basys2_map.ncd build/basys2.ngd build/basys2.pcf

$(PAR_NCD): $(MAP_NCD)
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/par -w build/basys2_map.ncd build/basys2.ncd build/basys2.pcf

$(BIT): $(PAR_NCD)
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/trce -v 10 -o build/basys2.twr build/basys2.ncd build/basys2.pcf
	cd $(TARGET_ROOT) && $(ISE_ENV) $(ISE_BIN)/bitgen -w build/basys2.ncd build/basys2.bit

$(addsuffix -verilog,$(TARGETS)):
	$(MAKE) TARGET=$(patsubst %-verilog,%,$@) verilog

$(addsuffix -bit,$(TARGETS)):
	$(MAKE) TARGET=$(patsubst %-bit,%,$@) bit

clean:
	rm -rf $(BUILD_DIR)
