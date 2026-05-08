#-------------------------------------------------------------------------------
PERF_CNT_INC_MAKEFILE    := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
PERF_CNT_INC_DIR         := $(dir $(PERF_CNT_INC_MAKEFILE))
PERF_CNT_HDL_DIRECTORY   := $(abspath $(PERF_CNT_INC_DIR)/../hdl)
PERF_CNT_HVL_DIRECTORY   := $(abspath $(PERF_CNT_INC_DIR)/../hvl)

export ALL_VERILOG_INCLUDE   +=

export ALL_VERILOG_HDL_FILES += \
        $(PERF_CNT_HDL_DIRECTORY)/performance_counter.sv

export ALL_VERILOG_HVL_FILES += \
        $(PERF_CNT_HVL_DIRECTORY)/performance_counter_tb.sv
