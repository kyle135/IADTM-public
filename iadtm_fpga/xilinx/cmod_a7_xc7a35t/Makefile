TARGET ?= tg16
TARGETS := tg16

BOARD_ROOT   := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT   := $(abspath $(BOARD_ROOT)/../../..)
IP_ROOT      := $(IADTM_ROOT)/iadtm_ip
TARGET_ROOT  := $(BOARD_ROOT)/$(TARGET)
BUILD_DIR    := $(TARGET_ROOT)/build

include ../../inc/tools.mk

VIVADO_BIN := $(XILINX_VIVADO_HOME)/bin/vivado
PART       := xc7a35tcpg236-1
TOP        := cmod_a7_top
XDC        := $(BOARD_ROOT)/cmod_a7.xdc

# tg16.sv and its siblings live in the shared consoles unit; this board
# points at them by relative path rather than duplicating the core RTL,
# mirroring how the EP4CE6 Quartus flow (basys2_xc3s250e/tg16/syn) already
# reuses the same files.
TG16_CONSOLE_ROOT := $(IP_ROOT)/units/consoles/tg16
TG16_SOURCES := \
	$(wildcard $(IP_ROOT)/units/cpu/huc_6280/hdl/*.sv) \
	$(IP_ROOT)/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv \
	$(IP_ROOT)/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
	$(IP_ROOT)/units/display/vga/hdl/vga_syn_counters.sv \
	$(wildcard $(TG16_CONSOLE_ROOT)/hdl/*.sv) \
	$(wildcard $(BOARD_ROOT)/tg16/hdl/*.sv)

SOURCES := $($(shell printf '%s' $(TARGET) | tr '[:lower:]' '[:upper:]')_SOURCES)
SOURCES_TCL := $(BUILD_DIR)/sources.tcl
SYNTH_DCP   := $(BUILD_DIR)/post_synth.dcp
BIT         := $(BUILD_DIR)/cmod_a7.bit

ifeq ($(filter $(TARGET),$(TARGETS)),)
$(error TARGET must be one of: $(TARGETS) (nes/sms still fit on Basys2 and are not ported here))
endif

.PHONY: all verilog synth bit clean tool-check display

tool-check:
	@test -x $(VIVADO_BIN) || { echo "Missing Xilinx Vivado: $(VIVADO_BIN)" >&2; exit 1; }

display: tool-check
	@echo "VIVADO_BIN: $(VIVADO_BIN)"
	@echo "PART: $(PART)"

all: bit

$(SOURCES_TCL): $(SOURCES) Makefile | tool-check
	mkdir -p $(BUILD_DIR)
	printf 'set SOURCES {\n' > $@
	for f in $(SOURCES); do printf '  %s\n' "$$f" >> $@; done
	printf '}\n' >> $@

verilog: $(SOURCES_TCL)
	cd $(TARGET_ROOT) && $(VIVADO_BIN) -mode batch -source ../tcl/lint.tcl \
		-tclargs build/sources.tcl $(TOP) $(PART)

synth: $(SYNTH_DCP)

$(SYNTH_DCP): $(SOURCES_TCL) $(XDC) $(BOARD_ROOT)/tcl/synth.tcl
	cd $(TARGET_ROOT) && $(VIVADO_BIN) -mode batch -source ../tcl/synth.tcl \
		-tclargs build/sources.tcl $(XDC) $(PART) $(TOP)

bit: $(BIT)

$(BIT): $(SYNTH_DCP) $(BOARD_ROOT)/tcl/impl.tcl
	cd $(TARGET_ROOT) && $(VIVADO_BIN) -mode batch -source ../tcl/impl.tcl \
		-tclargs build/post_synth.dcp build/cmod_a7.bit

clean:
	rm -rf $(BUILD_DIR)
