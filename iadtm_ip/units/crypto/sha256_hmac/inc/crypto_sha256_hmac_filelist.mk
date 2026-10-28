#----------------------------------------------------------------------------------------
# Locate our top-level paths
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

#----------------------------------------------------------------------------------------
# Local directories
#----------------------------------------------------------------------------------------
CRYPTO_SHA256HMAC_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
CRYPTO_SHA256HMAC_HDL_DIRECTORY := $(abspath $(CRYPTO_SHA256HMAC_DIRECTORY)/hdl)
CRYPTO_SHA256HMAC_HVL_DIRECTORY := $(abspath $(CRYPTO_SHA256HMAC_DIRECTORY)/hvl)

# ch, maj, ror, shl, shr
include $(abspath $(IADTM_IP_DIRECTORY)/units/crypto/common/inc/crypto_common_filelist.mk)

#----------------------------------------------------------------------------------------
# Verilog HDL files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_k.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_w.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_rnd.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_sigma0.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_sigma1.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_compress.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac.sv

#----------------------------------------------------------------------------------------
# Verilog HVL files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(CRYPTO_SHA256HMAC_HVL_DIRECTORY)/sha256_hmac_tb.sv
