# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := sgi_iris_4d70
UNIT_NAME  := sgi_iris_4d70
TOP_NAME   := sgi_iris_4d70

# Planning only (FEAT-088): no RTL or bench yet, so there is no verilator_all and the
# regression does not pick this unit up.
include $(THIS_MAKEFILE_DIRECTORY)/inc/sgi_iris_4d70_filelist.mk
.DEFAULT_GOAL := help

help:
	@echo "SGI IRIS 4D/70 (FEAT-088): planning only, no targets yet."
	@echo "See README.md for the plan."

clean:
	@true

.PHONY: help clean
