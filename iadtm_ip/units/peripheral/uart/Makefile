#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
SHELL     := /bin/bash
WHOAMI    := $(shell whoami)
HOST_TYPE := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#------------------------------------------------------------------------------
# Design variables
# Reusable protocol component library (transmitter, receiver, timing generator,
# ser/deser). uart_receiver is the representative synthesis top.
IP_NAME   := peripheral
UNIT_NAME := uart
TOP_NAME  := uart_receiver
LIBRELANE_TOP  := uart_receiver
VERILATOR_USE_UVM := 0
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
# Directed self-checking testbenches for the transmitter and the receiver. They
# are added here rather than in the shared uart_filelist.mk so the apb_uart /
# axim_uart wrappers that include that filelist pull in the core RTL without
# dragging in the testbenches. `make verilator_all` builds and runs both.
ALL_VERILOG_HVL_FILES += $(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/uart_transmitter_tb.sv)
ALL_VERILOG_HVL_FILES += $(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/uart_receiver_tb.sv)
TOPS              := uart_transmitter uart_receiver
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#
# Protocol component library: real RTL plus directed self-checking testbenches
# (hvl/uart_transmitter_tb.sv, hvl/uart_receiver_tb.sv). `make verilator_all`
# runs both under Verilator; `make synthesize_design` / `make librelane_synth`
# (inc/tools.mk) synthesize the uart_receiver top. The cores are also exercised
# through the apb_uart / axim_uart wrappers.
#------------------------------------------------------------------------------
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f *.vcd
	-rm -f *.vvp
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -rf obj_dir_*

iverilog_all: .iverilog.simulate.timestamp iverilog_receive

verilator_all: .verilator.simulate.timestamp

iverilog_receive:
	$(IVERILOG) -g2012 -Wall -s uart_serial_to_parallel_tb \
		-o uart_serial_to_parallel_tb.vvp \
		hdl/uart_serial_to_parallel.sv hvl/uart_serial_to_parallel_tb.sv
	$(VVP) -n uart_serial_to_parallel_tb.vvp

.PHONY: clean iverilog_all iverilog_receive verilator_all synthesize_design
