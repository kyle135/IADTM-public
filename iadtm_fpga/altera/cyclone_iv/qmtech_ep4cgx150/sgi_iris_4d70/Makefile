# Author: Kyle D. Gilsdorf
# The SGI IRIS 4D/70 on the QMTECH EP4CGX150 core board and its I/O board: see README.md.
# PROM=<256 KB image> is SGI's CPU PROM, which is not in this repository; a bitstream holds it
# too, so everything built goes to WORK, outside the repository.
SHELL     := /bin/bash
UNIT      := $(abspath ../../../../../iadtm_ip/units/computer/sgi_iris_4d70)
IADTM_IP_DIRECTORY := $(abspath ../../../../../iadtm_ip)
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(UNIT)/inc/sgi_iris_4d70_filelist.mk
.DEFAULT_GOAL := help
QUARTUS   ?= /NAS/tools/altera/18.0lite/quartus/bin
WORK      ?= /tmp/sgi_iris_4d70_top
PYTHON    ?= python3
SEED      ?= 1
SEEDS     ?= 1 2 3
# What the NVRAM holds at power-on: the console on serial port 0, and bootmode d (every
# power-on test, then the prompt) or m (three tests, then the prompt)
NVRAM_SET ?= --set console=d --set bootmode=d
IP_HDL    := $(call uniq,$(ALL_VERILOG_HDL_FILES))
IP_INC    := $(call uniq,$(ALL_VERILOG_INCLUDE))
SD_CTL    := $(IADTM_IP_DIRECTORY)/units/peripheral/sdram/hdl/sdram_256m16_controller.sv
TOP_HDL   := $(SD_CTL) $(addprefix $(CURDIR)/hdl/,sgi_sdram.sv sgi_sd_disk.sv sgi_iris_4d70_top.sv)
VLT       := $(or $(VERILATOR),verilator)
VSIM      := $(VLT) --binary --sv --timing -O3 --x-assign fast -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -Wno-MULTITOP -j 0

.PHONY: help check sdram_check disk_check lint sim board_check monitor_check images build program
help:
	@echo "  check          sdram_check, disk_check, lint and board_check"
	@echo "  sdram_check    the RAM bridge against the checking SDRAM model"
	@echo "  disk_check     the microSD disk against a card model, with faults"
	@echo "  lint           the whole image"
	@echo "  board_check    the image running the 4D/70's own test PROM, as tools/ip4sim.py does"
	@echo "  monitor_check  the image running SGI's PROM to its prompt, with a disk boot (PROM=)"
	@echo "  build          Quartus: $(WORK)/sgi_iris_4d70_top.sof (PROM=)"
	@echo "  program        load it over JTAG"

check: sdram_check disk_check lint board_check

sdram_check:
	mkdir -p $(WORK)
	$(VSIM) --top-module sgi_sdram_tb --Mdir $(WORK)/sdram -o sim $(SD_CTL) hdl/sgi_sdram.sv ../hvl/sdram_model.sv \
	  hvl/sgi_sdram_tb.sv > $(WORK)/sdram.log 2>&1
	set -e; for s in $(SEEDS); do $(WORK)/sdram/sim +verilator+seed+$$s | tee $(WORK)/sdram_$$s.log | grep -v '^-'; \
	  grep -q 'RESULT: PASS' $(WORK)/sdram_$$s.log; done

disk_check:
	mkdir -p $(WORK)
	$(VSIM) --top-module sgi_sd_disk_tb --Mdir $(WORK)/disk -o sim hdl/sgi_sd_disk.sv hvl/sgi_sd_card_model.sv \
	  hvl/sgi_sd_disk_tb.sv > $(WORK)/disk.log 2>&1
	set -e; for s in $(SEEDS); do for v in "" +V1; do \
	  $(WORK)/disk/sim +verilator+seed+$$s $$v | tee $(WORK)/disk_$$s$$v.log | grep -v '^-'; \
	  grep -q 'RESULT: PASS' $(WORK)/disk_$$s$$v.log; done; done

# Only this directory's own files must be clean here; the unit's lint covers the rest
lint:
	mkdir -p $(WORK)
	$(VLT) --lint-only -Wall -Wno-fatal -Wno-UNOPTFLAT --sv --timing --top-module sgi_iris_4d70_top $(addprefix -I,$(IP_INC)) \
	  $(IP_HDL) $(TOP_HDL) ../hvl/sys_pll_model.sv > $(WORK)/lint.log 2>&1
	! grep -E '^%(Warning|Error).*$(CURDIR)/hdl/' $(WORK)/lint.log
	! grep -E '^%Error' $(WORK)/lint.log
	grep -q 'V e r i l a t i o n' $(WORK)/lint.log
	@echo "lint: PASS"

$(WORK)/top/sim: $(IP_HDL) $(TOP_HDL) $(wildcard hvl/*.sv)
	mkdir -p $(WORK)
	$(VSIM) --top-module sgi_iris_4d70_top_tb $(addprefix -I,$(IP_INC)) --Mdir $(WORK)/top -o sim $(IP_HDL) $(TOP_HDL) \
	  hvl/sgi_sd_card_model.sv hvl/sgi_iris_4d70_top_tb.sv > $(WORK)/top.log 2>&1
sim: $(WORK)/top/sim

# The bench reads prom.hex and nvram.hex from where it runs
BOARD_D := $(WORK)/board
MON_D   := $(WORK)/monitor
hex4     = od -An -v -tx1 -w4 $(1) | tr -d ' '
hex1     = od -An -v -tx1 -w1 $(1) | tr -d ' '

# The unit's own test PROM (sw/board_test.c) on the whole image: the console from the serial pin
# and the card afterwards must be the reference model's
board_check: sim
	$(MAKE) -C $(UNIT) TOP_D=$(BOARD_D) $(BOARD_D)/prom.bin
	set -e; cd $(BOARD_D); $(call hex4,prom.bin) > prom.hex; \
	$(PYTHON) $(UNIT)/tools/mknvram.py nvram.bin $(NVRAM_SET); $(call hex1,nvram.bin) > nvram.hex; \
	$(PYTHON) -c "import random; r=random.Random(70); open('disk.img','wb').write(bytes(r.getrandbits(8) for _ in range(4096*512)))"; \
	$(call hex1,disk.img) > disk.hex; printf 'END OF TEST' > script.txt; \
	$(PYTHON) $(UNIT)/tools/ip4sim.py prom.bin --nvram nvram.bin --disk disk.img --max 5000000 \
	  --stop-on 'END OF TEST' > model.txt 2> model.log; \
	$(call hex1,disk.img) > disk_model.hex; \
	../top/sim +BAUD=38400 +DISK=disk.hex +SCRIPT=script.txt +CONSOLE=rtl.txt +DISK_OUT=disk_rtl.hex > sim.log 2>&1; \
	grep -v '^-' sim.log | tail -2; grep -q 'RESULT: PASS' sim.log; diff model.txt rtl.txt; \
	grep -v '^//' disk_rtl.hex | cmp - disk_model.hex; echo "board_check: console and disk match ip4sim.py"

# SGI's PROM, as the unit's monitor_check: bootmode m, then help, printenv and dkboot from the card
monitor_check: sim
	@test -f "$(PROM)" || { echo "PROM=<flat 256 KB image> needed ($(UNIT)/doc/sources.md)"; exit 1; }
	mkdir -p $(MON_D)
	$(MAKE) -C $(UNIT) MON_D=$(MON_D) $(MON_D)/disk.hex
	set -e; cd $(MON_D); $(call hex4,$(abspath $(PROM))) > prom.hex; \
	$(PYTHON) $(UNIT)/tools/mknvram.py nvram.bin --set bootmode=m --set console=d; $(call hex1,nvram.bin) > nvram.hex; \
	printf '>> \thelp\n>> \tprintenv\n>> \tboot -f dksc(0,1,8)dkboot\n>> ' > script.txt; \
	( $(PYTHON) $(UNIT)/tools/ip4sim.py $(abspath $(PROM)) --nvram nvram.bin --max 90000000 --save mon.pkl --save-on '>> ' \
	    > /dev/null 2>&1; \
	  $(PYTHON) $(UNIT)/tools/ip4sim.py $(abspath $(PROM)) --load mon.pkl --disk disk.img --max 30000000 \
	    --input 'help\rprintenv\rboot -f dksc(0,1,8)dkboot\r' > model.txt 2> model.log ) & \
	../top/sim +DISK=disk.hex +SCRIPT=script.txt +CONSOLE=rtl.txt > sim.log 2>&1; wait; \
	grep -v '^-' sim.log | tail -2; grep -q 'RESULT: PASS' sim.log; grep -q 'blocks: good' rtl.txt; \
	diff model.txt rtl.txt; echo "monitor_check: PASS"

# Quartus. The project is made in WORK from syn/'s pins, settings and constraints.
images:
	@test -f "$(PROM)" || { echo "PROM=<flat 256 KB image> needed ($(UNIT)/doc/sources.md)"; exit 1; }
	@test "$$(stat -c %s $(PROM))" = 262144 || { echo "$(PROM) is not 256 KB"; exit 1; }
	mkdir -p $(WORK)/quartus
	$(call hex4,$(PROM)) > $(WORK)/quartus/prom.hex
	$(PYTHON) $(UNIT)/tools/mknvram.py $(WORK)/quartus/nvram.bin $(NVRAM_SET)
	$(call hex1,$(WORK)/quartus/nvram.bin) > $(WORK)/quartus/nvram.hex
	{ cat syn/sgi_iris_4d70_top.qsf; echo 'set_global_assignment -name SEED $(SEED)'; \
	  for d in $(abspath $(IP_INC)); do echo "set_global_assignment -name SEARCH_PATH $$d"; done; \
	  echo 'set_global_assignment -name VERILOG_FILE $(abspath ../hdl/sys_pll.v)'; \
	  for f in $(abspath $(IP_HDL) $(TOP_HDL)); do echo "set_global_assignment -name SYSTEMVERILOG_FILE $$f"; done; \
	  echo 'set_global_assignment -name SDC_FILE $(CURDIR)/syn/sgi_iris_4d70_top.sdc'; \
	} > $(WORK)/quartus/sgi_iris_4d70_top.qsf

build: images
	set -e; cd $(WORK)/quartus; for t in map fit asm sta; do \
	  $(QUARTUS)/quartus_$$t sgi_iris_4d70_top > $$t.log 2>&1 || { grep -m20 '^ *Error' $$t.log; exit 1; }; done; \
	grep -E '^(Total|Embedded|Device|Fitter Status)' sgi_iris_4d70_top.fit.summary; \
	grep -E '^Type|^Slack|^TNS' sgi_iris_4d70_top.sta.summary; \
	if grep -E '^Slack *: *-' sgi_iris_4d70_top.sta.summary; then echo "TIMING NOT MET"; exit 1; fi; \
	cp sgi_iris_4d70_top.sof ..

program:
	$(QUARTUS)/quartus_pgm -m jtag -o "p;$(WORK)/sgi_iris_4d70_top.sof"
