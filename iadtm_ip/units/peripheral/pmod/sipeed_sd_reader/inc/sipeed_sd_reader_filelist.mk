# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
SIPEED_SD_READER_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
SIPEED_SD_READER_HDL_DIRECTORY := $(abspath $(SIPEED_SD_READER_DIRECTORY)/hdl)
SIPEED_SD_READER_INCLUDE       := $(abspath $(SIPEED_SD_READER_DIRECTORY)/inc)
# The RTL is shared with iCESugar_sd_reader; only the wiring differs.
SIPEED_SD_READER_SHARED_HDL := $(abspath $(SIPEED_SD_READER_DIRECTORY)/../iCESugar_sd_reader/hdl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(SIPEED_SD_READER_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SIPEED_SD_READER_SHARED_HDL)/sd_reader.v \
	$(SIPEED_SD_READER_SHARED_HDL)/spi_byte.v \
	$(abspath $(SIPEED_SD_READER_DIRECTORY)/../sipeed_dtx2/hdl)/dtx2_mux.sv \
	$(SIPEED_SD_READER_HDL_DIRECTORY)/sd_zedboard.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(abspath $(SIPEED_SD_READER_DIRECTORY)/../iCESugar_sd_reader/hvl)/sd_card_model.sv \
	$(abspath $(SIPEED_SD_READER_DIRECTORY)/hvl)/sd_zedboard_tb.sv
