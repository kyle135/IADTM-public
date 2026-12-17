# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
DIGILENT_SD_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
DIGILENT_SD_INCLUDE   := $(abspath $(DIGILENT_SD_DIRECTORY)/inc)
# No RTL of its own: sipeed_sd_reader's ZedBoard top, which wraps iCESugar_sd_reader's
# sd_reader, finds the module's pins, so it reads the PmodSD unchanged.
DIGILENT_SD_SHARED_HDL := $(abspath $(DIGILENT_SD_DIRECTORY)/../iCESugar_sd_reader/hdl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(DIGILENT_SD_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DIGILENT_SD_SHARED_HDL)/sd_reader.v \
	$(DIGILENT_SD_SHARED_HDL)/spi_byte.v \
	$(abspath $(DIGILENT_SD_DIRECTORY)/../sipeed_dtx2/hdl)/dtx2_mux.sv \
	$(abspath $(DIGILENT_SD_DIRECTORY)/../sipeed_sd_reader/hdl)/sd_zedboard.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (shared with iCESugar_sd_reader and sipeed_sd_reader)
ALL_VERILOG_HVL_FILES += \
	$(abspath $(DIGILENT_SD_DIRECTORY)/../iCESugar_sd_reader/hvl)/sd_card_model.sv \
	$(abspath $(DIGILENT_SD_DIRECTORY)/../sipeed_sd_reader/hvl)/sd_zedboard_tb.sv
