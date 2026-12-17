# Author: Kyle D. Gilsdorf
SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := crypto
UNIT_NAME := sha256_hmac
TOP_NAME := sha256_hmac
LIBRELANE_TOP := $(TOP_NAME)
# sha256_hmac_k.sv uses unpacked-array ports (output wire [N-1:0] K[R]), which Yosys's
# native read_verilog -sv frontend can't parse; the shared LibreLane step uses slang.
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/crypto/sha256_hmac/inc/crypto_sha256_hmac_filelist.mk)
TOPS := $(TOP_NAME)
# Constraints for the vendor place-and-route targets (make xilinx_impl / altera_impl). The
# top has 337 ports (the 256-bit digest), more than either default part has pins: Vivado
# runs out of context, and Quartus keeps the data buses and the digest as virtual pins.
XILINX_IMPL_XDC := $(THIS_MAKEFILE_DIRECTORY)syn/sha256_hmac.xdc
ALTERA_IMPL_SDC := $(THIS_MAKEFILE_DIRECTORY)syn/sha256_hmac.sdc
XILINX_IMPL_OOC := 1
ALTERA_IMPL_VIRTUAL_PINS := i_key_data* i_msg_data* o_digest*
VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
# The crypto/common filelist also brings in that unit's own bench
VERILOG_HVL_FILES := $(filter-out %/common_tb.sv,$(sort $(ALL_VERILOG_HVL_FILES)))
clean:
	-rm -rf obj_dir_*
	-rm -f *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir work
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all
