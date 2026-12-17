# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := sgi_iris_4d340
UNIT_NAME  := sgi_iris_4d340
TOP_NAME   := sgi_iris_4d340

# Planning only (FEAT-045): no RTL or bench yet, so there is no verilator_all and the
# regression does not pick this unit up.
include $(THIS_MAKEFILE_DIRECTORY)/inc/sgi_iris_4d340_filelist.mk
.DEFAULT_GOAL := help

help:
	@echo "SGI IRIS 4D/340 (FEAT-045): planning only, no targets yet."
	@echo "See README.md for the plan."

clean:
	@true

.PHONY: help clean
