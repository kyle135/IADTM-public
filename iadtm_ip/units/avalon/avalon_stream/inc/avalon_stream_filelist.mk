# Author: Kyle D. Gilsdorf
AVST_INC_MAKEFILE    := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
AVST_INC_DIR         := $(dir $(AVST_INC_MAKEFILE))
AVST_HDL_DIRECTORY   := $(abspath $(AVST_INC_DIR)/../hdl)
AVST_HVL_DIRECTORY   := $(abspath $(AVST_INC_DIR)/../hvl)

export ALL_VERILOG_INCLUDE   +=

export ALL_VERILOG_HDL_FILES += \
	$(AVST_HDL_DIRECTORY)/avalon_stream.sv

export ALL_VERILOG_HVL_FILES += \
	$(AVST_HVL_DIRECTORY)/avalon_stream_tb.sv
