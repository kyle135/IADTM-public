#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../../)
IADTM_VIP_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../vip)
#----------------------------------------------------------------------------------------
# Localism
CRYPTO_SHA256HMAC_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/Crypto/units/SHA256HMAC/hdl)
CRYPTO_SHA256HMAC_HDL_INCLUDE := $(abspath $(IADTM_IP_DIRECTORY)/units/Crypto/units/SHA256HMAC/inc)
#----------------------------------------------------------------------------------------
#
include $(IADTM_IP_DIRECTORY)/units/Crypto/units/common/inc/CRYPTO_COMMON_filelist.mk
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_HDL_INCLUDE += -incdir $(CRYPTO_SHA256HMAC_HDL_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES  += \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/SHA256HMAC_K.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/SHA256HMAC_W.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/SHA256HMAC_RND.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/SHA256HMAC_Sigma0.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/SHA256HMAC_Sigma1.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/SHA256HMAC.sv
#----------------------------------------------------------------------------------------
# Specify VHDL Files
export ALL_VHDL_HDL_FILES += ""
