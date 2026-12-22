# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := sgi_iris_4d70
UNIT_NAME  := sgi_iris_4d70
TOP_NAME   := sgi_iris_4d70

# Gate 6 (FEAT-088) is under way: the board's blocks come one at a time, each with its own
# check; there is no system top level yet, so there is no verilator_all.
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(THIS_MAKEFILE_DIRECTORY)/inc/sgi_iris_4d70_filelist.mk
.DEFAULT_GOAL := help

PYTHON        ?= python3
LIO_SEEDS     ?= 1 2 3
LIO_COUNT     ?= 20000
NVRAM_SEEDS   ?= 1 2 3
NVRAM_COUNT   ?= 3000
MEM_SEEDS     ?= 1 2 3
MEM_COUNT     ?= 20000
SCSI_SEEDS    ?= 1 4 5 6
SCSI_COUNT    ?= 1500
VME_SEEDS     ?= 1 2 3
VME_COUNT     ?= 20000

help:
	@echo "SGI IRIS 4D/70 (FEAT-088). Targets:"
	@echo "  lio_check   ip4_lio (local I/O registers) against ip4sim.py, seeds $(LIO_SEEDS)"
	@echo "  nvram_check ip4_nvram (NVRAM and DS1215 clock) against ip4sim.py, seeds $(NVRAM_SEEDS)"
	@echo "  mem_check   ip4_mem (memory controller with parity) against ip4sim.py, seeds $(MEM_SEEDS)"
	@echo "  scsi_check  ip4_scsi (WD33C93, disks, SCSI DMA) against ip4sim.py, seeds $(SCSI_SEEDS)"
	@echo "  vme_check   ip4_vme (VME space, no cards) against ip4sim.py, seeds $(VME_SEEDS)"

# The local I/O registers, replaying vectors that tools/lio_vectors.py makes with the
# reference model. One build per seed: the PROM contents are parameters.
lio_check:
	set -e; for s in $(LIO_SEEDS); do \
	  d=obj_dir_lio_$$s; mkdir -p $$d; \
	  $(PYTHON) $(SGI_IRIS_4D70_DIRECTORY)/tools/lio_vectors.py --seed $$s --count $(LIO_COUNT) \
	    --out $$d/vectors.txt --params $$d/ip4_lio_params.svh 2> /dev/null; \
	  $(VERILATOR) --binary --timing -Wall -Wno-fatal -Wno-TIMESCALEMOD -sv -I$$d \
	    --top-module ip4_lio_tb --Mdir $$d -o sim \
	    $(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_lio.sv $(SGI_IRIS_4D70_HVL_DIRECTORY)/ip4_lio_tb.sv > $$d/build.log 2>&1; \
	  ./$$d/sim +VECTORS=$$d/vectors.txt | tee $$d/sim.log | grep -E 'RESULT|FAIL'; \
	  grep -q 'RESULT: PASS' $$d/sim.log; \
	done

# The NVRAM and its DS1215 clock, the same way: tools/nvram_vectors.py makes the vectors,
# the NVRAM image (nvram.hex, read from the run directory) and the clock's start time.
nvram_check:
	set -e; for s in $(NVRAM_SEEDS); do \
	  d=obj_dir_nvram_$$s; mkdir -p $$d; \
	  $(PYTHON) $(SGI_IRIS_4D70_DIRECTORY)/tools/nvram_vectors.py --seed $$s --count $(NVRAM_COUNT) \
	    --out $$d/vectors.txt --params $$d/ip4_nvram_params.svh --image $$d/nvram.hex 2> /dev/null; \
	  $(VERILATOR) --binary --timing -Wall -Wno-fatal -Wno-TIMESCALEMOD -sv -I$$d \
	    --top-module ip4_nvram_tb --Mdir $$d -o sim \
	    $(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_nvram.sv $(SGI_IRIS_4D70_HVL_DIRECTORY)/ip4_nvram_tb.sv > $$d/build.log 2>&1; \
	  (cd $$d && ./sim +VECTORS=vectors.txt) | tee $$d/sim.log | grep -E 'RESULT|FAIL'; \
	  grep -q 'RESULT: PASS' $$d/sim.log; \
	done

# The memory controller with parity: tools/mem_vectors.py makes the vectors. One build.
mem_check:
	set -e; d=obj_dir_mem; mkdir -p $$d; \
	$(VERILATOR) --binary --timing -Wall -Wno-fatal -Wno-TIMESCALEMOD -sv \
	  --top-module ip4_mem_tb --Mdir $$d -o sim \
	  $(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_mem.sv $(SGI_IRIS_4D70_HVL_DIRECTORY)/ip4_mem_tb.sv > $$d/build.log 2>&1; \
	for s in $(MEM_SEEDS); do \
	  $(PYTHON) $(SGI_IRIS_4D70_DIRECTORY)/tools/mem_vectors.py --seed $$s --count $(MEM_COUNT) \
	    --out $$d/vectors_$$s.txt 2> /dev/null; \
	  ./$$d/sim +VECTORS=$$d/vectors_$$s.txt +verilator+seed+$$s | tee $$d/sim_$$s.log | grep -E 'RESULT|FAIL'; \
	  grep -q 'RESULT: PASS' $$d/sim_$$s.log; \
	done

# The SCSI block: tools/scsi_vectors.py makes the vectors, the disk images before and
# after, and the targets' parameters. One build per seed (the targets are parameters).
scsi_check:
	set -e; for s in $(SCSI_SEEDS); do \
	  d=obj_dir_scsi_$$s; mkdir -p $$d; \
	  $(PYTHON) $(SGI_IRIS_4D70_DIRECTORY)/tools/scsi_vectors.py --seed $$s --count $(SCSI_COUNT) \
	    --dir $$d 2> /dev/null; \
	  $(VERILATOR) --binary --timing -Wall -Wno-fatal -Wno-TIMESCALEMOD -sv -I$$d \
	    --top-module ip4_scsi_tb --Mdir $$d -o sim \
	    $(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_scsi_disk.sv $(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_wd33c93.sv \
	    $(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_scsi.sv $(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_mem.sv \
	    $(SGI_IRIS_4D70_HVL_DIRECTORY)/ip4_scsi_tb.sv > $$d/build.log 2>&1; \
	  (cd $$d && ./sim +VECTORS=vectors.txt +verilator+seed+$$s) | tee $$d/sim.log | grep -E 'RESULT|FAIL'; \
	  grep -q 'RESULT: PASS' $$d/sim.log; \
	done

# VME space and the DMA port it shares with the SCSI: tools/vme_vectors.py. One build.
vme_check:
	set -e; d=obj_dir_vme; mkdir -p $$d; \
	$(VERILATOR) --binary --timing -Wall -Wno-fatal -Wno-TIMESCALEMOD -sv \
	  --top-module ip4_vme_tb --Mdir $$d -o sim \
	  $(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_vme.sv $(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_mem.sv \
	  $(SGI_IRIS_4D70_HVL_DIRECTORY)/ip4_vme_tb.sv > $$d/build.log 2>&1; \
	for s in $(VME_SEEDS); do \
	  $(PYTHON) $(SGI_IRIS_4D70_DIRECTORY)/tools/vme_vectors.py --seed $$s --count $(VME_COUNT) \
	    --out $$d/vectors_$$s.txt 2> /dev/null; \
	  ./$$d/sim +VECTORS=$$d/vectors_$$s.txt +verilator+seed+$$s | tee $$d/sim_$$s.log | grep -E 'RESULT|FAIL'; \
	  grep -q 'RESULT: PASS' $$d/sim_$$s.log; \
	done

clean:
	-rm -rf obj_dir_*

.PHONY: help clean lio_check nvram_check mem_check scsi_check vme_check
