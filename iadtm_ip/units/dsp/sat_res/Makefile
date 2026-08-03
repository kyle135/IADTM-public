SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := dsp
UNIT_NAME := sat_res
TOPS :=

include $(IADTM_IP_DIRECTORY)/inc/tools.mk

clean: clean_global

.PHONY: clean
