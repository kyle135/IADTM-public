#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
IADTM_VIP_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
#----------------------------------------------------------------------------------------
# Localism
CRYPTO_SHA256HMAC_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/crypto/sha256_hmac/hdl)
CRYPTO_SHA256HMAC_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/crypto/sha256_hmac/inc)
CRYPTO_SHA256HMAC_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/crypto/sha256_hmac/hvl)
#----------------------------------------------------------------------------------------
#
include $(IADTM_IP_DIRECTORY)/units/crypto/common/inc/crypto_common_filelist.mk
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_HDL_INCLUDE += -incdir $(CRYPTO_SHA256HMAC_HDL_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES  += \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_k.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_w.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_rnd.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_sigma0.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_sigma1.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac.sv

#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES  += \
	$(CRYPTO_SHA256HMAC_HVL_DIRECTORY)/sha256_hmac_tb.sv

#----------------------------------------------------------------------------------------
# Specify VHDL Files
export ALL_VHDL_HDL_FILES += ""
