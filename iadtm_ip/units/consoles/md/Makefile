#------------------------------------------------------------------------------
# Sega Mega Drive / Genesis console unit
#------------------------------------------------------------------------------
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := consoles
UNIT_NAME  := md
TOP_NAME   := md

# Planning only (FEAT-047): no RTL or bench yet, so there is no verilator_all and the
# regression does not pick this unit up.
include $(THIS_MAKEFILE_DIRECTORY)/inc/md_filelist.mk
.DEFAULT_GOAL := help

help:
	@echo "Sega Mega Drive / Genesis (FEAT-047): planning only, no targets yet."
	@echo "See README.md for the plan."

clean:
	@true

.PHONY: help clean
