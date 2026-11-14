#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
CH376_WRITER_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
CH376_WRITER_HDL_DIRECTORY := $(abspath $(CH376_WRITER_DIRECTORY)/hdl)
CH376_WRITER_INCLUDE       := $(abspath $(CH376_WRITER_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(CH376_WRITER_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(CH376_WRITER_HDL_DIRECTORY)/ch376_writer.v \
	$(CH376_WRITER_HDL_DIRECTORY)/uart_rx.v \
	$(CH376_WRITER_HDL_DIRECTORY)/uart_tx.v
