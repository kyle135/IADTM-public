BOARD_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
BUILD_DIR := $(BOARD_ROOT)/build

include ../../inc/tools.mk

SV2V    := $(SV2V_HOME)/bin/sv2v
ISE_BIN := $(XILINX_ISE_HOME)/bin/lin64
ISE_ENV := env -u LD_LIBRARY_PATH XILINX=$(XILINX_ISE_HOME)
PART    := xc5vlx50t-1-ff1136

SOURCES := $(wildcard $(BOARD_ROOT)/hdl/*.sv)
TOP_MODULE := fpga_top

BUILD_V := $(BUILD_DIR)/ml505.v
BUILD_NGC := $(BUILD_DIR)/ml505.ngc
BUILD_NGD := $(BUILD_DIR)/ml505.ngd
MAP_NCD := $(BUILD_DIR)/ml505_map.ncd
PAR_NCD := $(BUILD_DIR)/ml505.ncd
PCF := $(BUILD_DIR)/ml505.pcf
BIT := $(BUILD_DIR)/ml505.bit

IMPACT := $(ISE_BIN)/impact

.PHONY: all verilog synth bit timing program clean tool-check display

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

$(BUILD_NGC): $(BUILD_V) $(BOARD_ROOT)/ml505.xst
	printf 'verilog work "build/ml505.v"\n' > $(BUILD_DIR)/ml505.prj
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/xst -ifn ml505.xst -ofn build/ml505.syr

$(BUILD_NGD): $(BUILD_NGC) $(BOARD_ROOT)/ml505.ucf
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/ngdbuild -p $(PART) -uc ml505.ucf build/ml505.ngc build/ml505.ngd

$(MAP_NCD): $(BUILD_NGD)
	cd $(BOARD_ROOT) && $(ISE_ENV) $(ISE_BIN)/map -p $(PART) -o build/ml505_map.ncd build/ml505.ngd build/ml505.pcf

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

clean:
	rm -rf $(BUILD_DIR)
