# Author: Kyle D. Gilsdorf
# Globalism
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
IADTM_VIP_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
XILINX_IP_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../external_ip/Xilinx)
XILINX_VIP_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../external_vip/Xilinx)
FPGA_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../FPGA)
# Localism
CRYPTO_COMMON_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/crypto/common/hdl)
CRYPTO_COMMON_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/crypto/common/inc)
CRYPTO_COMMON_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/crypto/common/hvl)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_HDL_INCLUDE += -incdir $(CRYPTO_COMMON_HDL_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES  += \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/ch.sv \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/maj.sv \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/ror.sv \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/shl.sv \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/shr.sv

#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES  += \
	$(CRYPTO_COMMON_HVL_DIRECTORY)/common_tb.sv

#----------------------------------------------------------------------------------------
# Specify VHDL Files
export ALL_VHDL_HDL_FILES += ""
