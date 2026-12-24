# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := sgi_iris_4d70
UNIT_NAME  := sgi_iris_4d70
TOP_NAME   := sgi_iris_4d70

# Gate 6 (FEAT-088) is under way: the board's blocks come one at a time, each with its own
# check, and top_check runs the whole system.
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(THIS_MAKEFILE_DIRECTORY)/inc/sgi_iris_4d70_filelist.mk
.DEFAULT_GOAL := help
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))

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
TOP_SEEDS     ?= 1 2 3
TRACE_SEEDS   ?= 1 2 3 4 5 6 7 8
TRACE_BLOCKS  ?= 200
TRACE_JOBS    ?= 6
MIPS_CROSS    ?= mips-linux-gnu-

help:
	@echo "SGI IRIS 4D/70 (FEAT-088). Targets:"
	@echo "  lio_check   ip4_lio (local I/O registers) against ip4sim.py, seeds $(LIO_SEEDS)"
	@echo "  nvram_check ip4_nvram (NVRAM and DS1215 clock) against ip4sim.py, seeds $(NVRAM_SEEDS)"
	@echo "  mem_check   ip4_mem (memory controller with parity) against ip4sim.py, seeds $(MEM_SEEDS)"
	@echo "  scsi_check  ip4_scsi (WD33C93, disks, SCSI DMA) against ip4sim.py, seeds $(SCSI_SEEDS)"
	@echo "  vme_check   ip4_vme (VME space, no cards) against ip4sim.py, seeds $(VME_SEEDS)"
	@echo "  lint        the whole system, sgi_iris_4d70"
	@echo "  prom_check  the whole system running SGI's PROM (PROM=<256 KB image>), up to STOP"
	@echo "  quartus_fit the whole system through Quartus for the QMTECH board (size and Fmax)"
	@echo "  monitor_check  the PROM's monitor: help, printenv and a boot from disk, against ip4sim.py (PROM=)"
	@echo "  top_check   the whole system running sw/board_test.c, against ip4sim.py, seeds $(TOP_SEEDS)"
	@echo "  trace_check the CPU's trace, instruction by instruction, against ip4sim.py: the test PROM and"
	@echo "              random programs, seeds $(TRACE_SEEDS)"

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

# Lint the whole system. The board's own files must have no warnings; the core's are listed
# in lint.log and not counted.
lint:
	$(VERILATOR) --lint-only -Wall -Wno-fatal -sv --top-module sgi_iris_4d70 \
	  $(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES) > lint.log 2>&1
	@! grep -E '^%(Warning|Error)[^:]*: [^ ]*(sgi_iris_4d70|scn2681|i8254)/' lint.log
	@echo "lint: sgi_iris_4d70 with every block, no warnings in the board's files"

# The whole board running our own test PROM (sw/), and the reference model running the same
# image: the console text and the disk afterwards must be the same. The PROM is 256 KB.
TOP_D := obj_dir_top
TOP_HVL := $(SGI_IRIS_4D70_HVL_DIRECTORY)/ip4_trace_monitor.sv $(SGI_IRIS_4D70_HVL_DIRECTORY)/sgi_iris_4d70_tb.sv
$(TOP_D)/prom.bin: sw/start.S sw/board_test.c
	mkdir -p $(TOP_D)
	$(MIPS_CROSS)gcc -EB -march=r3000 -mfp32 -mhard-float -mabi=32 -mno-abicalls -fno-pic -G0 -O1 -Wall -ffreestanding \
	  -fno-builtin -fno-delayed-branch -fno-toplevel-reorder -nostdlib -Wl,-N -Wl,-Ttext=0xBFC00000 -Wl,-e,_start -Wl,--build-id=none \
	  -o $(TOP_D)/prom.elf sw/start.S sw/board_test.c
	$(MIPS_CROSS)objcopy -O binary -j .text -j .rodata -j .rodata.str1.4 -j .rodata.cst4 -j .rodata.cst8 --pad-to=0xBFC40000 $(TOP_D)/prom.elf $@

$(TOP_D)/sim: $(VERILOG_HDL_FILES) $(TOP_HVL)
	mkdir -p $(TOP_D)
	$(VERILATOR) --binary --timing -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -sv -j 0 -O3 --top-module sgi_iris_4d70_tb \
	  $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(TOP_D) -o sim $(VERILOG_HDL_FILES) $(TOP_HVL) > $(TOP_D)/build.log 2>&1

$(TOP_D)/disk.hex: $(TOP_D)/prom.bin Makefile
	set -e; d=$(TOP_D); \
	od -An -v -tx1 -w4 $$d/prom.bin | tr -d ' ' > $$d/prom.hex; \
	$(PYTHON) -c "import random,sys; r=random.Random(70); b=bytes(r.getrandbits(8) for _ in range(64*512)); \
	  open('$$d/disk.img','wb').write(b); \
	  open('$$d/sysid.bin','wb').write(bytes([0x80]+list(range(1,32)))); \
	  open('$$d/idprom.bin','wb').write(bytes.fromhex('f0e1d2c3b4a5968778695a4b3c2d1e0f00112233445566778899aabbccddeeff'))"; \
	od -An -v -tx1 -w1 $$d/disk.img | tr -d ' ' > $$d/disk.hex

top_check: $(TOP_D)/sim $(TOP_D)/disk.hex
	set -e; d=$(TOP_D); cp $$d/disk.img $$d/disk_model.img; \
	$(PYTHON) tools/ip4sim.py $$d/prom.bin --disk $$d/disk_model.img --idprom $$d/idprom.bin --sysid $$d/sysid.bin \
	  --switches 0x1284 --max 5000000 --stop-on 'END OF TEST' > $$d/model.txt 2> $$d/model.log; \
	grep -q 'END OF TEST' $$d/model.txt; \
	od -An -v -tx1 -w1 $$d/disk_model.img | tr -d ' ' > $$d/disk_model.hex; \
	pids=; for s in $(TOP_SEEDS); do \
	  ( ./$$d/sim +PROM=$$d/prom.hex +DISK=$$d/disk.hex +CONSOLE=$$d/rtl_$$s.txt +DISK_OUT=$$d/disk_$$s.hex \
	      +verilator+seed+$$s > $$d/sim_$$s.log 2>&1; grep -E 'RESULT|rror|FAIL' $$d/sim_$$s.log; \
	    grep -q 'RESULT: PASS' $$d/sim_$$s.log && diff $$d/model.txt $$d/rtl_$$s.txt > $$d/diff_$$s.txt && \
	    grep -v '^//' $$d/disk_$$s.hex | diff -q - $$d/disk_model.hex > /dev/null && \
	    echo "top_check: seed $$s, console and disk match ip4sim.py" ) & pids="$$pids $$!"; \
	done; rc=0; for p in $$pids; do wait $$p || rc=1; done; exit $$rc

# The CPU's trace on the whole board against the model (tools/ip4_trace.py): the test PROM, then
# random programs (tools/trace_random.py), a file of results each. SGI's PROM can be traced too:
# give prom_check PROM_ARGS="+TRACE=<file>" (about 25 bytes an instruction)
TRACE_D := obj_dir_trace
TRACE_RUNS := $(TRACE_D)/prom.ok $(TRACE_SEEDS:%=$(TRACE_D)/%.ok)
trace_check:
	@mkdir -p $(TRACE_D); rm -f $(TRACE_RUNS)
	@$(MAKE) --no-print-directory $(TOP_D)/sim $(TOP_D)/disk.hex
	@$(MAKE) --no-print-directory -k -j $(TRACE_JOBS) $(TRACE_RUNS)
	@echo "trace_check: PASS, the test PROM and $(words $(TRACE_SEEDS)) random programs"
$(TRACE_D)/prom.ok:
	@cp $(TOP_D)/disk.img $(TRACE_D)/prom.img
	@./$(TOP_D)/sim +PROM=$(TOP_D)/prom.hex +DISK=$(TOP_D)/disk.hex +CONSOLE=$(TRACE_D)/prom.con \
	  +TRACE=$(TRACE_D)/prom.txt +verilator+seed+1 > $(TRACE_D)/prom.sim.log 2>&1
	@$(PYTHON) tools/ip4_trace.py $(TOP_D)/prom.bin $(TRACE_D)/prom.txt --disk $(TRACE_D)/prom.img \
	  --idprom $(TOP_D)/idprom.bin --sysid $(TOP_D)/sysid.bin --switches 0x1284 > $(TRACE_D)/prom.log 2>&1; \
	  s=$$?; echo "test PROM:"; grep -v cpucfg $(TRACE_D)/prom.log; exit $$s
	@touch $@
$(TRACE_D)/%.ok:
	@$(PYTHON) tools/trace_random.py --seed $* --blocks $(TRACE_BLOCKS) --out $(TRACE_D)/$*.bin
	@od -An -v -tx1 -w4 $(TRACE_D)/$*.bin | tr -d ' ' > $(TRACE_D)/$*.hex
	@./$(TOP_D)/sim +PROM=$(TRACE_D)/$*.hex +DISK=$(TOP_D)/disk.hex +CONSOLE=$(TRACE_D)/$*.con \
	  +TRACE=$(TRACE_D)/$*.txt +TRACE_LOOP=20 +MAX=6000000 +verilator+seed+$* > $(TRACE_D)/$*.sim.log 2>&1
	@grep -q TRACE_LOOP $(TRACE_D)/$*.sim.log || { echo "random program $*: did not end"; exit 1; }
	@$(PYTHON) tools/ip4_trace.py $(TRACE_D)/$*.bin $(TRACE_D)/$*.txt > $(TRACE_D)/$*.log 2>&1; \
	  s=$$?; echo "random program $*:"; cat $(TRACE_D)/$*.log; exit $$s
	@touch $@

# SGI's own CPU PROM on the whole board: its console output. The PROM is not in this
# repository (doc/sources.md); PROM names the flat 256 KB image
PROM_D    := obj_dir_prom
# 4D1-3.1 (-010) prints other text there: PROM_STOP="SCSI controller"
PROM_STOP ?= Starting SCSI
PROM_ARGS ?=
prom_build:
	mkdir -p $(PROM_D)
	@$(VERILATOR) --binary --timing -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -sv -j 0 -O3 --x-assign fast -CFLAGS "-O2" \
	  --top-module sgi_iris_4d70_prom_tb $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(PROM_D) -o sim $(VERILOG_HDL_FILES) \
	  $(SGI_IRIS_4D70_HVL_DIRECTORY)/ip4_trace_monitor.sv $(SGI_IRIS_4D70_HVL_DIRECTORY)/sgi_iris_4d70_prom_tb.sv > $(PROM_D)/build.log 2>&1
prom_check: prom_build
	@test -f "$(PROM)" || { echo "PROM=<flat 256 KB image> needed (doc/sources.md)"; exit 1; }
	od -An -v -tx1 -w4 $(PROM) | tr -d ' ' > $(PROM_D)/prom.hex
	./$(PROM_D)/sim +PROM=$(PROM_D)/prom.hex +CONSOLE=$(PROM_D)/console.txt "+STOP=$(PROM_STOP)" $(PROM_ARGS) | tee $(PROM_D)/sim.log
	@grep -q 'STOP seen' $(PROM_D)/sim.log && ! grep -qi 'fail' $(PROM_D)/console.txt

# Quartus synthesis, fit and timing of sgi_iris_4d70 at 25 MHz on the QMTECH board's FPGA, with
# virtual pins (sw/quartus_fit.sh; QUARTUS_BIN names the tools)
quartus_fit:
	@HDL_FILES="$(abspath $(VERILOG_HDL_FILES))" HDL_INCLUDE="$(abspath $(VERILOG_INCLUDE))" sw/quartus_fit.sh

# The PROM's command monitor: NVRAM with bootmode=m skips most power-on tests, then help,
# printenv and dkboot from the SCSI disk. The console must match ip4sim.py's.
MON_D := $(PROM_D)/monitor
$(MON_D)/disk.img: tools/dkboot.S tools/mkvh.py
	mkdir -p $(MON_D)
	$(MIPS_CROSS)gcc -EB -march=r3000 -mfp32 -mabi=32 -mno-abicalls -fno-pic -G0 -c tools/dkboot.S -o $(MON_D)/dkboot.o
	$(MIPS_CROSS)ld -EB -Ttext=0x80100000 -e _start -N $(MON_D)/dkboot.o -o $(MON_D)/dkboot.elf
	$(MIPS_CROSS)objcopy -O binary -j .text -j .data $(MON_D)/dkboot.elf $(MON_D)/dkboot.bin
	$(PYTHON) tools/mkvh.py $@ --size 2 --coff dkboot=$(MON_D)/dkboot.bin@0x80100000
$(MON_D)/disk.hex: $(MON_D)/disk.img
	od -An -v -tx1 -w1 $< | tr -d ' ' > $@
monitor_check: prom_build $(MON_D)/disk.hex
	@test -f "$(PROM)" || { echo "PROM=<flat 256 KB image> needed (doc/sources.md)"; exit 1; }
	set -e; d=$(MON_D); \
	$(PYTHON) tools/mknvram.py $$d/nvram.bin --set bootmode=m --set console=d; \
	od -An -v -tx1 -w4 $(PROM) | tr -d ' ' > $$d/prom.hex; \
	od -An -v -tx1 -w1 $$d/nvram.bin | tr -d ' ' > $$d/nvram.hex; \
	printf '>> \thelp\n>> \tprintenv\n>> \tboot -f dksc(0,1,8)dkboot\n>> \n' > $$d/script.txt; \
	( $(PYTHON) tools/ip4sim.py $(PROM) --nvram $$d/nvram.bin --max 90000000 --save $$d/mon.pkl --save-on '>> ' \
	    > /dev/null 2>&1; \
	  $(PYTHON) tools/ip4sim.py $(PROM) --load $$d/mon.pkl --disk $$d/disk.img --max 30000000 \
	  --input 'help\rprintenv\rboot -f dksc(0,1,8)dkboot\r' > $$d/model.txt 2> $$d/model.log ) & \
	./$(PROM_D)/sim +PROM=$(MON_D)/prom.hex +NVRAM=$(MON_D)/nvram.hex +DISK=$(MON_D)/disk.hex +BLOCKS=4096 \
	  +SCRIPT=$(MON_D)/script.txt +CONSOLE=$(MON_D)/rtl.txt > $(MON_D)/sim.log 2>&1; wait; \
	grep -E 'typed|STOP|TIMEOUT|rror' $(MON_D)/sim.log; \
	grep -q 'STOP seen' $(MON_D)/sim.log && grep -q 'blocks: good' $(MON_D)/rtl.txt && \
	diff $(MON_D)/model.txt $(MON_D)/rtl.txt && echo "monitor_check: PASS"

clean:
	-rm -rf obj_dir_* lint.log

.PHONY: help clean lio_check nvram_check mem_check scsi_check vme_check lint top_check trace_check prom_build prom_check quartus_fit monitor_check
