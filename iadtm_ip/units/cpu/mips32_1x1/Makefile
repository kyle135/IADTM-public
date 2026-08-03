SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := cpu
UNIT_NAME := mips32_1x1
TOPS :=

include $(IADTM_IP_DIRECTORY)/inc/tools.mk

clean: clean_global

.PHONY: clean
