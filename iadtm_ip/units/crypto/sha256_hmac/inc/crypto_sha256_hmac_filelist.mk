# Author: Kyle D. Gilsdorf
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

# ch and maj from crypto/common. Only those two: ror, shl and shr default a parameter to
# $clog2, which XST (make xilinx_ise_synth, the ML505 flow) cannot parse, and the
# Sigma rotations here are fixed bit selects.
CRYPTO_COMMON_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/crypto/common/hdl)

#----------------------------------------------------------------------------------------
# Verilog HDL files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/ch.sv \
	$(CRYPTO_COMMON_HDL_DIRECTORY)/maj.sv \
	$(CRYPTO_SHA256HMAC_HDL_DIRECTORY)/sha256_hmac_k.sv \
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
