#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
SIPEED_DVI_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
SIPEED_DVI_HDL_DIRECTORY := $(abspath $(SIPEED_DVI_DIRECTORY)/hdl)
SIPEED_DVI_INCLUDE       := $(abspath $(SIPEED_DVI_DIRECTORY)/inc)
# The TMDS encoder is the verified one from display/dvi.
SIPEED_DVI_TMDS_HDL      := $(abspath $(SIPEED_DVI_DIRECTORY)/../../../display/dvi/hdl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(SIPEED_DVI_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SIPEED_DVI_HDL_DIRECTORY)/dvi_demo.v \
	$(SIPEED_DVI_TMDS_HDL)/tmds_encoder.sv \
	$(abspath $(SIPEED_DVI_DIRECTORY)/../sipeed_dtx2/hdl)/dtx2_mux.sv \
	$(SIPEED_DVI_HDL_DIRECTORY)/dvi_zedboard.sv
