SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := consoles
UNIT_NAME := snes
TOPS :=
# Target device: Cyclone IV GX 150.
ALTERA_SYNTH_DEVICE := EP4CGX150DF31I7

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
# The system benches run the 5A22 and SPC700 cores, so their files are on the list too.
include $(IADTM_IP_DIRECTORY)/units/cpu/ricoh_5a22/inc/ricoh_5a22_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/cpu/sony_spc700/inc/sony_spc700_filelist.mk
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/inc/snes_filelist.mk)

VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))

clean: clean_global

# $(call snes_bench,<top module>) builds and runs one standalone bench.
define snes_bench
	$(VERILATOR) --binary --sv --timing --top-module $(1) \
	    -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir /tmp/$(1) -o sim $(VERILOG_HDL_FILES) $(SNES_HVL_DIRECTORY)/$(1).sv
	/tmp/$(1)/sim
endef

muldiv_check:
	$(call snes_bench,snes_muldiv_tb)

timing_check:
	$(call snes_bench,snes_timing_tb)

joypad_check:
	$(call snes_bench,snes_joypad_tb)

clkdiv_check:
	$(call snes_bench,snes_clkdiv_tb)

bbus_check:
	$(call snes_bench,snes_bbus_tb)

apu_check:
	$(call snes_bench,snes_apu_tb)

ppu_check:
	$(call snes_bench,snes_ppu_tb)

ppu_sys_check:
	$(call snes_bench,snes_ppu_sys_tb)

dma_check:
	$(call snes_bench,snes_dma_tb)

cpu_io_check:
	$(call snes_bench,snes_cpu_io_tb)

snes_check:
	$(call snes_bench,snes_tb)

# Third-party LoROM image (not stored here), e.g. cputest-basic.sfc from gilyon/snes-tests.
rom_check:
	@test -n "$(SNES_ROM)" || { echo "usage: make rom_check SNES_ROM=<path to .sfc>"; exit 2; }
	$(VERILATOR) --binary --sv --timing --top-module snes_rom_tb -O3 --x-assign fast \
	    -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir /tmp/snes_rom_tb -o sim $(VERILOG_HDL_FILES) $(SNES_HVL_DIRECTORY)/snes_rom_tb.sv
	/tmp/snes_rom_tb/sim +ROM=$(abspath $(SNES_ROM))

lint:
	$(foreach m,muldiv timing joypad clkdiv dma bbus ppu apu cpu_io,$(VERILATOR) --lint-only -Wall $(addprefix -I,$(VERILOG_INCLUDE)) --top-module snes_$(m) $(VERILOG_HDL_FILES);)
	$(VERILATOR) --lint-only -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -Wno-UNOPTFLAT --top-module snes $(VERILOG_HDL_FILES)

check: lint muldiv_check timing_check joypad_check clkdiv_check dma_check bbus_check ppu_check apu_check cpu_io_check snes_check ppu_sys_check

# Quartus map+fit+sta of each block on the EP4CGX150DF31I7 (needs Quartus 18.0).
quartus_check:
	bash sw/quartus_fit.sh

.PHONY: clean lint muldiv_check timing_check joypad_check clkdiv_check dma_check bbus_check ppu_check apu_check ppu_sys_check cpu_io_check snes_check check rom_check quartus_check
