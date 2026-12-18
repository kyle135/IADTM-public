# FEAT-046: AXI4 crossbar and synchronous-SRAM byte-write controller
#-------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#-------------------------------------------------------------------------------
# Localism
AXIM_XBAR_HDL_DIRECTORY      := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_xbar/hdl)
AXIM_XBAR_HDL_INCLUDE        := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_xbar/inc)
AXIM_XBAR_HVL_DIRECTORY      := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_xbar/hvl)
#-------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(AXIM_XBAR_HDL_INCLUDE)
#-------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
        $(AXIM_XBAR_HDL_DIRECTORY)/axim_xbar_fifo.sv \
        $(AXIM_XBAR_HDL_DIRECTORY)/axim_xbar_arb.sv \
        $(AXIM_XBAR_HDL_DIRECTORY)/axim_xbar_decerr.sv \
        $(AXIM_XBAR_HDL_DIRECTORY)/axim_xbar.sv \
        $(AXIM_XBAR_HDL_DIRECTORY)/axim_sync_sram.sv

# axim_xbar_hvl_pkg.sv sorts first, ahead of the files that import it.
export ALL_VERILOG_HVL_FILES += \
        $(AXIM_XBAR_HVL_DIRECTORY)/axim_xbar_hvl_pkg.sv \
        $(AXIM_XBAR_HVL_DIRECTORY)/axim_xbar_tb_awq.sv \
        $(AXIM_XBAR_HVL_DIRECTORY)/axim_xbar_tb_master.sv \
        $(AXIM_XBAR_HVL_DIRECTORY)/axim_xbar_tb_sram.sv \
        $(AXIM_XBAR_HVL_DIRECTORY)/axim_xbar_tb_stab.sv \
        $(AXIM_XBAR_HVL_DIRECTORY)/axim_xbar_tb.sv
