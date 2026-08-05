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
# ser/deser). uart_receiver is the most-connected module (it instantiates
# uart_serial_to_parallel and uart_transmitter, which pulls in
# uart_parallel_to_serial), so it is used as the representative synthesis top.
IP_NAME   := peripheral
UNIT_NAME := uart
TOP_NAME  := uart_receiver
LIBRELANE_TOP  := uart_receiver
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
# The directed testbench targets uart_transmitter (the cleanly observable half
# of this component library; uart_receiver does not expose received data on a
# port). It is added here rather than in the shared uart_filelist.mk so the
# apb_uart / axim_uart wrappers that include that filelist pull in the core RTL
# without dragging in the testbench. TOPS overrides the sim top to the
# transmitter, while LIBRELANE_TOP (uart_receiver) keeps the broadest synth coverage.
ALL_VERILOG_HVL_FILES += $(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/uart_transmitter_tb.sv)
TOPS              := uart_transmitter
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#
# Protocol component library: real RTL plus a directed self-checking testbench
# for the TX path (hvl/uart_transmitter_tb.sv). `make iverilog_all` runs the TB;
# `make synthesize_design` / `make librelane_synth` (inc/tools.mk) synthesize the
# uart_receiver top. The cores are also exercised through the apb_uart /
# axim_uart wrappers.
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

iverilog_all: .iverilog.simulate.timestamp iverilog_receive

iverilog_receive:
	$(IVERILOG) -g2012 -Wall -s uart_serial_to_parallel_tb \
		-o uart_serial_to_parallel_tb.vvp \
		hdl/uart_serial_to_parallel.sv hvl/uart_serial_to_parallel_tb.sv
	$(VVP) -n uart_serial_to_parallel_tb.vvp

.PHONY: clean iverilog_all iverilog_receive synthesize_design
