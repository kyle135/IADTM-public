#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
# Define System Variables
SHELL := /bin/bash
WHOAMI := $(shell whoami)
HOST_TYPE := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#------------------------------------------------------------------------------
# Design variables
IP_NAME := cpu
UNIT_NAME := mips32_1
TOP_NAME := mips32_1
# Heavy SV use (packages, typed/string params) — use the slang frontend
# for ORFS Yosys synthesis instead of the native read_verilog -sv reader.
ORFS_FRONTEND := slang
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(TOP_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS := $(sort $(MIPS32_1_TOPS))
C_INCLUDE := $(call uniq, $(ALL_C_INCLUDE))
C_FILES := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
# Clean
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript
	-rm -f *.bin
	-rm -f *.hex
	-rm -f *.o
	-rm -f program

# Compile MIPS Code
compile_c_code:
	mips-linux-gnu-gcc \
		-g \
		-c \
		sw/program.S \
		-o program.o
	# Extract only .text (instructions) into a flat binary
	mips-linux-gnu-objcopy -j .text -O binary program.o program.bin
	# Emit 32-bit instruction words in hex, one per line
	hexdump -v -e '1/4 "%08x\n"' program.bin > sw/program.hex
	@echo "program.hex ready (raw machine code)"

# Convenience target to just ensure hex exists
program.hex: compile_c_code
	@true

# Simulate
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

# Synthesize
synthesize_design: clean_global

.PHONY: clean compile_c_code program.hex xilinx_all synthesize_design
