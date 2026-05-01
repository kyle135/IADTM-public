#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
FIFO_TO_BRAM_HDL_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_bram/hdl)
FIFO_TO_BRAM_HDL_INCLUDE         := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_bram/inc)
FIFO_TO_BRAM_HVL_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_bram/hvl)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(FIFO_TO_BRAM_HDL_INCLUDE) $(FIFO_TO_BRAM_HVL_DIRECTORY) $(FIFO_TO_BRAM_HVL_DIRECTORY)/interface/src
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(FIFO_TO_BRAM_HDL_DIRECTORY)/fifo_to_bram.sv

export ALL_VERILOG_HVL_FILES   += \
	$(FIFO_TO_BRAM_HVL_DIRECTORY)/interface/src/fifo_to_bram_interface.sv \
	$(FIFO_TO_BRAM_HVL_DIRECTORY)/fifo_to_bram_hdl_pkg.sv \
	$(FIFO_TO_BRAM_HVL_DIRECTORY)/fifo_to_bram_uvm_tb.sv
