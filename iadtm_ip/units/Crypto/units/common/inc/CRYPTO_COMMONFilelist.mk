# Globalism
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../../)
IADTM_VIP_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
XILINX_IP_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../external_ip/Xilinx)
XILINX_VIP_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../external_vip/Xilinx)
FPGA_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../FPGA)
# Localism
CRYPTO_COMMON_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/Crypto/units/common/hdl)
CRYPTO_COMMON_HDL_INCLUDE := $(abspath $(IADTM_IP_DIRECTORY)/units/Crypto/units/common/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_HDL_INCLUDE += -incdir $(CRYPTO_COMMON_HDL_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES  += \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/Ch.sv \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/Maj.sv \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/ROR.sv \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/SHL.sv \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/SHR.sv

#----------------------------------------------------------------------------------------
# Specify VHDL Files
export ALL_VHDL_HDL_FILES += ""
