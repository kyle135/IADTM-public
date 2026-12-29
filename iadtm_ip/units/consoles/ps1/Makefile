# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# PS1 console unit - standalone CPU integration smoke
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
PS1_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(PS1_DIRECTORY)/inc/ps1_filelist.mk

VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
FPGA_SYNTH_TOP       := ps1
LIBRELANE_TOP        := $(FPGA_SYNTH_TOP)
# The console's own HDL stays out of VERILOG_HDL_FILES (the smoke benches compile
# single files from it), so add it here
LIBRELANE_HDL_FILES  += $(PS1_HDL_FILES)
# FPGA synthesis (xilinx_synth, altera_synth) leaves main RAM, the BIOS, sound RAM and VRAM
# outside, for a board's DDR, as the ZedBoard build does (HW-020), and targets that board's
# part. SYNTH_EXT_MEM=0 puts them on chip: 3 MB of RAM and the 512 KB BIOS are about 1,000
# RAMB36, and Vivado checks block RAM capacity during synthesis, so that needs the xcu50.
SYNTH_EXT_MEM        ?= 1
ifeq ($(SYNTH_EXT_MEM),1)
FPGA_SYNTH_DEFINES   += PS1_EXT_MEM=1 PS1_EXT_VRAM=1
XILINX_SYNTH_PART    := xc7z020clg484-1
else
XILINX_SYNTH_PART    := xcu50-fsvh2104-2-e
endif
FPGA_SYNTH_HDL_FILES := $(VERILOG_HDL_FILES) $(PS1_HDL_FILES)
CPU_TB_NAME       := ps1_cpu_tb
CPU_TB_FILE       := $(PS1_DIRECTORY)/hvl/$(CPU_TB_NAME).sv
CPU_DUT_FILE      := $(PS1_DIRECTORY)/hdl/ps1_cpu.sv
MEMORY_TB_NAME    := ps1_memory_tb
MEMORY_TB_FILE    := $(PS1_DIRECTORY)/hvl/$(MEMORY_TB_NAME).sv
IO_TB_NAME        := ps1_io_tb
CDROM_TB_NAME     := ps1_cdrom_tb
CDROM_SYS_NAME    := ps1_cdrom_system_tb
CDROM_SYS_DIR     := obj_dir_$(CDROM_SYS_NAME)
RAM_FILE          := $(PS1_DIRECTORY)/hdl/ps1_ram.sv
BIOS_FILE         := $(PS1_DIRECTORY)/hdl/ps1_bios.sv

# Gate 1 instruction-trace suite: directed and constrained-random programs run on
# ps1_cpu and on the R3000A reference interpreter (sw/tools/ps1_mips_ref.py), and the
# traces must match. The directed programs need a MIPS cross toolchain (MIPS_CROSS).
TRACE_TB_NAME      := ps1_cpu_trace_tb
TRACE_TB_FILE      := $(PS1_DIRECTORY)/hvl/$(TRACE_TB_NAME).sv
TRACE_MONITOR_FILE := $(PS1_DIRECTORY)/hvl/ps1_cpu_trace_monitor.sv
TRACE_SIM          := obj_dir_$(TRACE_TB_NAME)/V$(TRACE_TB_NAME)
TRACE_BUILD        := obj_dir_$(TRACE_TB_NAME)/programs
# The same bench with the core's R3010 FPA (FPU_ENABLE = 1), which a PS1 does not have:
# every cpu_trace program, plus the FPA's own
FPA_TRACE_DIR      := obj_dir_$(TRACE_TB_NAME)_fpa
FPA_TRACE_TESTS     = $(CPU_TRACE_TESTS) fpa fpa_double
# The same bench with the R3000's TLB (TLB_ENABLE = 1), which a PS1 does not have: the
# TLB's own programs (with kuseg and kseg2 mapped, the PS1 programs' kuseg addresses miss)
TLB_TRACE_DIR      := obj_dir_$(TRACE_TB_NAME)_tlb
TLB_TRACE_TESTS     = tlb
CPU_TRACE_TESTS    := alu shift muldiv branch memory hazards load_delay hilo_overlap memory_map \
                      peripherals cdrom_spu gpu gpu_timing vram rect tri tri_random shade \
                      shade_random texrect texpoly texpoly_random lines lines_random spu spu_random spu_reverb cop0 exceptions \
                      interrupts irq_controller timers icache gte_regs gte_cmds gte_colour gte_irq encodings \
                      debugregs load_store posted_stores load_slot trace
# Programs for the ps1 top level only: the DMA controller is not in ps1_cpu_trace_tb
SYSTEM_ONLY_TESTS  := dma spu_fifo dcache
CPU_TRACE_SEEDS    ?= 1-20
CPU_TRACE_GTE_SEEDS ?= 1-10
CPU_TRACE_MEM_SEEDS ?= 1-20
CPU_TRACE_LENGTH   ?= 2000
CPU_TRACE_WAIT_MAX ?= 3
MIPS_CROSS         ?= mips-linux-gnu-
PYTHON             ?= python3
CPU_TRACE_RUN       = $(PYTHON) $(PS1_DIRECTORY)/sw/tools/run_cpu_trace.py --sim $(TRACE_SIM) \
		--build $(TRACE_BUILD) --wait-max $(CPU_TRACE_WAIT_MAX) --cross $(MIPS_CROSS)
CPU_TRACE_DIRECTED  = $(addprefix $(PS1_DIRECTORY)/sw/cpu/,$(addsuffix .S,$(CPU_TRACE_TESTS)))

# Gate 2 system trace: the same programs on the ps1 top level (ps1.sv decode, ps1_ram,
# ps1_bios loaded through BIOS_FILE)
SYSTEM_TRACE_DIRECTED = $(addprefix $(PS1_DIRECTORY)/sw/cpu/,$(addsuffix .S,$(CPU_TRACE_TESTS) $(SYSTEM_ONLY_TESTS)))
SYSTEM_TB_NAME     := ps1_trace_tb
SYSTEM_TB_FILE     := $(PS1_DIRECTORY)/hvl/$(SYSTEM_TB_NAME).sv
SYSTEM_SIM         := obj_dir_$(SYSTEM_TB_NAME)/V$(SYSTEM_TB_NAME)
SYSTEM_BUILD       := obj_dir_$(SYSTEM_TB_NAME)/programs
SYSTEM_TRACE_SEEDS ?= 1-10
SYSTEM_TRACE_GTE_SEEDS ?= 1-5
SYSTEM_TRACE_MEM_SEEDS ?= 1-10
# The same bench with main RAM, BIOS and sound RAM behind ps1_ddr and an AXI memory
# with random latency (the board's DDR path)
DDR_DIR            := obj_dir_$(SYSTEM_TB_NAME)_ddr
DDR_SIM            := $(DDR_DIR)/V$(SYSTEM_TB_NAME)
DDR_BUILD          := $(DDR_DIR)/programs
DDR_MODEL_FILE     := $(PS1_DIRECTORY)/hvl/ps1_axi_mem_model.sv
DDR_TRACE_SEEDS    ?= 1-5
DDR_TRACE_GTE_SEEDS ?= 1-2
DDR_TRACE_MEM_SEEDS ?= 1-10
# timers and gpu_timing self-check counts against spin loops sized for fast memory;
# behind DDR every (uncached BIOS) fetch is slow, so they run in cpu_trace and
# system_trace only. The trace comparison would still match.
DDR_TRACE_TESTS    := $(filter-out timers gpu_timing,$(CPU_TRACE_TESTS)) $(SYSTEM_ONLY_TESTS)
DDR_TRACE_DIRECTED  = $(addprefix $(PS1_DIRECTORY)/sw/cpu/,$(addsuffix .S,$(DDR_TRACE_TESTS)))

.PHONY: mdec_model mdec_smoke mdec_system scanout_smoke gpu_wait_smoke vram_ddr_smoke perf_smoke ddr_smoke cpu_smoke memory_smoke io_smoke card_smoke cdrom_smoke cdrom_system cpu_trace_build cpu_trace cpu_cycles_build system_trace_build system_trace \
	ddr_trace_build ddr_trace ddr_trace_big_build ddr_trace_big cpu_trace_fpa_build cpu_trace_fpa cpu_trace_tlb_build cpu_trace_tlb \
	top_lint sim clean

sim: top_lint mdec_model mdec_smoke mdec_system scanout_smoke gpu_wait_smoke vram_ddr_smoke perf_smoke ddr_smoke cpu_smoke memory_smoke io_smoke card_smoke cdrom_smoke cdrom_system cpu_trace system_trace ddr_trace ddr_trace_big \
	cpu_trace_fpa cpu_trace_tlb

# FEAT-085 step 1: the MDEC's reference model and its test-stream encoder check themselves
mdec_model:
	$(PYTHON) $(PS1_DIRECTORY)/sw/tools/ps1_mdec_ref.py selftest

# FEAT-085 step 2: ps1_mdec against the model's vectors, three seeds
MDEC_DIR   := obj_dir_ps1_mdec_tb
MDEC_SEEDS ?= 1 2 3
mdec_smoke:
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_mdec_tb \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir $(MDEC_DIR) -o Vps1_mdec_tb \
		$(PS1_DIRECTORY)/hdl/ps1_mdec.sv $(PS1_DIRECTORY)/hvl/ps1_mdec_tb.sv
	set -e; for s in $(MDEC_SEEDS); do \
		$(PYTHON) $(PS1_DIRECTORY)/sw/tools/ps1_mdec_ref.py vectors $(MDEC_DIR)/v$$s --seed $$s > /dev/null; \
		./$(MDEC_DIR)/Vps1_mdec_tb +IN=$(MDEC_DIR)/v$$s/mdec_in.hex +OUT=$(MDEC_DIR)/v$$s/mdec_out.hex +SEED=$$s; \
	done
	./$(MDEC_DIR)/Vps1_mdec_tb +IN=$(MDEC_DIR)/v1/mdec_in.hex +OUT=$(MDEC_DIR)/v1/mdec_out.hex +FAST

cpu_smoke:
	$(VERILATOR) --binary --sv --timing --top-module $(CPU_TB_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir obj_dir_$(CPU_TB_NAME) -o V$(CPU_TB_NAME) \
		$(VERILOG_HDL_FILES) $(CPU_DUT_FILE) $(CPU_TB_FILE)
	./obj_dir_$(CPU_TB_NAME)/V$(CPU_TB_NAME)

memory_smoke:
	$(VERILATOR) --binary --sv --timing --top-module $(MEMORY_TB_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP \
		--Mdir obj_dir_$(MEMORY_TB_NAME) -o V$(MEMORY_TB_NAME) \
		$(RAM_FILE) $(BIOS_FILE) $(MEMORY_TB_FILE)
	./obj_dir_$(MEMORY_TB_NAME)/V$(MEMORY_TB_NAME)

# The controller port: ps1_io with a ps1_digital_pad on each port
io_smoke:
	$(VERILATOR) --binary --sv --timing --top-module $(IO_TB_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP \
		--Mdir obj_dir_$(IO_TB_NAME) -o V$(IO_TB_NAME) \
		$(PS1_DIRECTORY)/hdl/ps1_io.sv $(PS1_DIRECTORY)/hdl/ps1_digital_pad.sv \
		$(PS1_DIRECTORY)/hvl/$(IO_TB_NAME).sv
	./obj_dir_$(IO_TB_NAME)/V$(IO_TB_NAME)

# The memory card: ps1_io with a pad and a ps1_memory_card on each port, three seeds
CARD_SEEDS ?= 1 2 3
card_smoke:
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_memory_card_tb \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir obj_dir_ps1_memory_card_tb -o Vps1_memory_card_tb \
		$(PS1_DIRECTORY)/hdl/ps1_io.sv $(PS1_DIRECTORY)/hdl/ps1_digital_pad.sv \
		$(PS1_DIRECTORY)/hdl/ps1_memory_card.sv $(PS1_DIRECTORY)/hvl/ps1_memory_card_tb.sv
	set -e; for s in $(CARD_SEEDS); do \
		./obj_dir_ps1_memory_card_tb/Vps1_memory_card_tb +SEED=$$s +verilator+seed+$$s; \
	done

# The CD-ROM drive: ps1_cdrom with a modelled disc
cdrom_smoke:
	$(VERILATOR) --binary --sv --timing -O3 --top-module $(CDROM_TB_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP \
		--Mdir obj_dir_$(CDROM_TB_NAME) -o V$(CDROM_TB_NAME) \
		$(PS1_DIRECTORY)/hdl/ps1_cdrom.sv $(PS1_DIRECTORY)/hvl/ps1_cd_disc_model.sv \
		$(PS1_DIRECTORY)/hvl/$(CDROM_TB_NAME).sv
	./obj_dir_$(CDROM_TB_NAME)/V$(CDROM_TB_NAME) +XA_LOG=obj_dir_$(CDROM_TB_NAME)/xa_log.txt
	python3 -I $(PS1_DIRECTORY)/sw/tools/ps1_xa_ref.py --selftest \
		--check obj_dir_$(CDROM_TB_NAME)/xa_log.txt

# The whole console reading sectors by DMA and playing an audio track from that disc
cdrom_system:
	$(VERILATOR) --binary --sv --timing -O3 --top-module $(CDROM_SYS_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir $(CDROM_SYS_DIR) -o V$(CDROM_SYS_NAME) \
		$(VERILOG_HDL_FILES) $(PS1_HDL_FILES) $(PS1_DIRECTORY)/hvl/ps1_cd_disc_model.sv \
		$(PS1_DIRECTORY)/hvl/$(CDROM_SYS_NAME).sv
	$(PYTHON) -c 'import os, sys; sys.path.insert(0, "$(PS1_DIRECTORY)/sw/tools"); \
		from run_cpu_trace import assemble; \
		os.replace(assemble("$(PS1_DIRECTORY)/sw/cpu/cdrom_dma.S", "$(CDROM_SYS_DIR)/cdrom_dma", \
		"$(MIPS_CROSS)")[0], "$(CDROM_SYS_DIR)/ps1_trace_bios.hex")'
	cd $(CDROM_SYS_DIR) && ./V$(CDROM_SYS_NAME)

# ps1_ddr (its write buffer and read cache, FEAT-087 steps 2-3) against a reference
# memory: three seeds with random AXI delays, a build with none, and a cache of 4 lines
DDR_SMOKE_SRC = $(PS1_DIRECTORY)/hdl/ps1_ddr.sv $(PS1_DIRECTORY)/hvl/ps1_axi_mem_model.sv \
	$(PS1_DIRECTORY)/hvl/ps1_ddr_tb.sv
ddr_smoke:
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_ddr_tb \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir obj_dir_ps1_ddr_tb -o Vps1_ddr_tb $(DDR_SMOKE_SRC)
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_ddr_tb -DMAX_WAIT=0 \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir obj_dir_ps1_ddr_tb_fast -o Vps1_ddr_tb $(DDR_SMOKE_SRC)
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_ddr_tb -DMC_LINES=2 \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir obj_dir_ps1_ddr_tb_small -o Vps1_ddr_tb $(DDR_SMOKE_SRC)
	for seed in 1 2 3; do ./obj_dir_ps1_ddr_tb/Vps1_ddr_tb +SEED=$$seed || exit 1; done
	./obj_dir_ps1_ddr_tb_fast/Vps1_ddr_tb +SEED=4
	./obj_dir_ps1_ddr_tb_small/Vps1_ddr_tb +SEED=5

# The performance counters a board reads over its PS GPIO (FEAT-087 step 1)
perf_smoke:
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_perf_tb \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir obj_dir_ps1_perf_tb -o Vps1_perf_tb \
		$(PS1_DIRECTORY)/hdl/ps1_perf.sv $(PS1_DIRECTORY)/hvl/ps1_perf_tb.sv
	./obj_dir_ps1_perf_tb/Vps1_perf_tb

# The GPU's scan-out in 24-bit and 15-bit colour (FEAT-085 step 4: films show 24-bit); then
# through ps1_vram_ddr's line buffer on the AXI model (FEAT-091 step 3): every mode, with
# random and the most AXI delays, no line late; and a port too slow, lines late and black
scanout_smoke:
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_gpu_scanout_tb \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir obj_dir_ps1_gpu_scanout_tb -o Vps1_gpu_scanout_tb \
		$(PS1_DIRECTORY)/hdl/ps1_gpu_scanout.sv $(PS1_DIRECTORY)/hvl/ps1_gpu_scanout_tb.sv
	./obj_dir_ps1_gpu_scanout_tb/Vps1_gpu_scanout_tb
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_scanout_ddr_tb \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir obj_dir_ps1_scanout_ddr_tb -o Vps1_scanout_ddr_tb \
		$(PS1_DIRECTORY)/hdl/ps1_gpu_scanout.sv $(PS1_DIRECTORY)/hdl/ps1_vram_ddr.sv \
		$(PS1_DIRECTORY)/hvl/ps1_axi_mem_model.sv $(PS1_DIRECTORY)/hvl/ps1_scanout_ddr_tb.sv
	set -e; cd obj_dir_ps1_scanout_ddr_tb; \
	./Vps1_scanout_ddr_tb +SEED=1 +verilator+seed+1 | tee random.log; grep -q "^PASS" random.log; \
	./Vps1_scanout_ddr_tb +SEED=2 +verilator+seed+2 +AXI_WORST +AXI_BEAT_WAIT=0 | tee worst.log; grep -q "^PASS" worst.log; \
	./Vps1_scanout_ddr_tb +SEED=3 +verilator+seed+3 +AXI_WORST +AXI_BEAT_WAIT=12 +EXPECT_LATE | tee late.log; \
	grep -q "^PASS" late.log

# FEAT-091 steps 1-2: GPUs whose VRAM makes them wait (a random model, and ps1_vram_ddr
# on the AXI model) draw what one on chip draws
GPU_WAIT_DIR   := obj_dir_ps1_gpu_wait_tb
GPU_WAIT_SEEDS ?= 1 2 3
gpu_wait_smoke:
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_gpu_wait_tb \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir $(GPU_WAIT_DIR) -o Vps1_gpu_wait_tb \
		$(PS1_DIRECTORY)/hdl/ps1_vram.sv $(PS1_DIRECTORY)/hdl/ps1_gpu_scanout.sv \
		$(PS1_DIRECTORY)/hdl/ps1_gpu.sv $(PS1_DIRECTORY)/hdl/ps1_vram_ddr.sv \
		$(PS1_DIRECTORY)/hvl/ps1_axi_mem_model.sv $(PS1_DIRECTORY)/hvl/ps1_gpu_wait_tb.sv
	set -e; for s in $(GPU_WAIT_SEEDS); do \
		./$(GPU_WAIT_DIR)/Vps1_gpu_wait_tb +SEED=$$s +verilator+seed+$$s | tee $(GPU_WAIT_DIR)/seed$$s.log; \
		grep -q "^PASS gpu_wait" $(GPU_WAIT_DIR)/seed$$s.log; \
		./$(GPU_WAIT_DIR)/Vps1_gpu_wait_tb +FIELDS +N=600 +AXI_WR_DEPTH=4 +SEED=$$s +verilator+seed+$$s | tee $(GPU_WAIT_DIR)/fields$$s.log; \
		grep -q "^PASS gpu_wait" $(GPU_WAIT_DIR)/fields$$s.log; \
	done

# FEAT-091 step 2: ps1_vram_ddr's cache and write buffer on the AXI model, against a
# reference memory: three seeds, then a cache of 128 rows with two buffer lines
VRAM_DDR_DIR   := obj_dir_ps1_vram_ddr_tb
VRAM_DDR_SEEDS ?= 1 2 3
vram_ddr_smoke:
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_vram_ddr_tb \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		--Mdir $(VRAM_DDR_DIR) -o Vps1_vram_ddr_tb \
		$(PS1_DIRECTORY)/hdl/ps1_vram_ddr.sv $(PS1_DIRECTORY)/hvl/ps1_axi_mem_model.sv \
		$(PS1_DIRECTORY)/hvl/ps1_vram_ddr_tb.sv
	set -e; for s in $(VRAM_DDR_SEEDS); do \
		./$(VRAM_DDR_DIR)/Vps1_vram_ddr_tb +SEED=$$s +verilator+seed+$$s | tee $(VRAM_DDR_DIR)/seed$$s.log; \
		grep -q "^PASS vram_ddr" $(VRAM_DDR_DIR)/seed$$s.log; \
		./$(VRAM_DDR_DIR)/Vps1_vram_ddr_tb +AXI_WR_DEPTH=4 +SEED=$$s +verilator+seed+$$s | tee $(VRAM_DDR_DIR)/queued$$s.log; \
		grep -q "^PASS vram_ddr" $(VRAM_DDR_DIR)/queued$$s.log; \
	done
	$(VERILATOR) --binary --sv --timing -O3 --top-module ps1_vram_ddr_tb \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		-DTB_CACHE_ROWS=128 -DTB_WB_LINES=2 \
		--Mdir $(VRAM_DDR_DIR)_small -o Vps1_vram_ddr_tb \
		$(PS1_DIRECTORY)/hdl/ps1_vram_ddr.sv $(PS1_DIRECTORY)/hvl/ps1_axi_mem_model.sv \
		$(PS1_DIRECTORY)/hvl/ps1_vram_ddr_tb.sv
	./$(VRAM_DDR_DIR)_small/Vps1_vram_ddr_tb +SEED=4 +verilator+seed+4 | tee $(VRAM_DDR_DIR)_small/seed4.log
	grep -q "^PASS vram_ddr" $(VRAM_DDR_DIR)_small/seed4.log

# FEAT-085 step 3: the MDEC in the console through DMA0, DMA1 and DMA2 (sw/cpu/mdec_dma.S)
MDEC_SYS_NAME := ps1_mdec_system_tb
MDEC_SYS_DIR  := obj_dir_$(MDEC_SYS_NAME)
mdec_system:
	$(VERILATOR) --binary --sv --timing -O3 --top-module $(MDEC_SYS_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir $(MDEC_SYS_DIR) -o V$(MDEC_SYS_NAME) \
		$(VERILOG_HDL_FILES) $(PS1_HDL_FILES) $(PS1_DIRECTORY)/hvl/$(MDEC_SYS_NAME).sv
	$(PYTHON) $(PS1_DIRECTORY)/sw/tools/ps1_mdec_ref.py system $(MDEC_SYS_DIR)/mdec_data.S
	( grep '^#define' $(MDEC_SYS_DIR)/mdec_data.S; \
	  echo '#include "$(abspath $(PS1_DIRECTORY))/sw/cpu/mdec_dma.S"'; \
	  grep -v '^#define' $(MDEC_SYS_DIR)/mdec_data.S ) \
		> $(MDEC_SYS_DIR)/mdec_system.S
	$(PYTHON) -c 'import os, sys; sys.path.insert(0, "$(PS1_DIRECTORY)/sw/tools"); \
		from run_cpu_trace import assemble; \
		os.replace(assemble("$(MDEC_SYS_DIR)/mdec_system.S", "$(MDEC_SYS_DIR)/mdec_system", \
		"$(MIPS_CROSS)")[0], "$(MDEC_SYS_DIR)/ps1_trace_bios.hex")'
	cd $(MDEC_SYS_DIR) && ./V$(MDEC_SYS_NAME)

cpu_trace_build:
	$(VERILATOR) --binary --sv --timing --top-module $(TRACE_TB_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir obj_dir_$(TRACE_TB_NAME) -o V$(TRACE_TB_NAME) \
		$(VERILOG_HDL_FILES) $(CPU_DUT_FILE) $(PS1_DIRECTORY)/hdl/ps1_irq.sv $(PS1_DIRECTORY)/hdl/ps1_timers.sv \
		$(PS1_DIRECTORY)/hdl/ps1_spu.sv $(PS1_DIRECTORY)/hdl/ps1_spu_ram.sv $(PS1_DIRECTORY)/hdl/ps1_cdrom.sv $(PS1_DIRECTORY)/hdl/ps1_io.sv $(PS1_DIRECTORY)/hdl/ps1_gpu.sv \
		$(PS1_DIRECTORY)/hdl/ps1_vram.sv $(PS1_DIRECTORY)/hdl/ps1_gpu_scanout.sv \
		$(PS1_DIRECTORY)/hdl/ps1_cpu_coprocessor_2.sv \
		$(TRACE_MONITOR_FILE) $(TRACE_TB_FILE)

cpu_trace: cpu_trace_build
	$(CPU_TRACE_RUN) --length $(CPU_TRACE_LENGTH) --seeds $(CPU_TRACE_SEEDS) \
		--gte-seeds $(CPU_TRACE_GTE_SEEDS) --mem-seeds $(CPU_TRACE_MEM_SEEDS) --directed $(CPU_TRACE_DIRECTED)

cpu_trace_fpa_build:
	$(VERILATOR) --binary --sv --timing --top-module $(TRACE_TB_NAME) -GFPA=1 \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir $(FPA_TRACE_DIR) -o V$(TRACE_TB_NAME) \
		$(VERILOG_HDL_FILES) $(CPU_DUT_FILE) $(PS1_DIRECTORY)/hdl/ps1_irq.sv $(PS1_DIRECTORY)/hdl/ps1_timers.sv \
		$(PS1_DIRECTORY)/hdl/ps1_spu.sv $(PS1_DIRECTORY)/hdl/ps1_spu_ram.sv $(PS1_DIRECTORY)/hdl/ps1_cdrom.sv $(PS1_DIRECTORY)/hdl/ps1_io.sv $(PS1_DIRECTORY)/hdl/ps1_gpu.sv \
		$(PS1_DIRECTORY)/hdl/ps1_vram.sv $(PS1_DIRECTORY)/hdl/ps1_gpu_scanout.sv \
		$(PS1_DIRECTORY)/hdl/ps1_cpu_coprocessor_2.sv \
		$(TRACE_MONITOR_FILE) $(TRACE_TB_FILE)

cpu_trace_fpa: cpu_trace_fpa_build
	$(PYTHON) $(PS1_DIRECTORY)/sw/tools/r3010_ref_test.py
	$(PYTHON) $(PS1_DIRECTORY)/sw/tools/run_cpu_trace.py --sim $(FPA_TRACE_DIR)/V$(TRACE_TB_NAME) \
		--build $(FPA_TRACE_DIR)/programs --wait-max $(CPU_TRACE_WAIT_MAX) --cross $(MIPS_CROSS) \
		--fpa --label cpu_trace_fpa \
		--directed $(addprefix $(PS1_DIRECTORY)/sw/cpu/,$(addsuffix .S,$(FPA_TRACE_TESTS)))

cpu_trace_tlb_build:
	$(VERILATOR) --binary --sv --timing --top-module $(TRACE_TB_NAME) -GTLB=1 \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir $(TLB_TRACE_DIR) -o V$(TRACE_TB_NAME) \
		$(VERILOG_HDL_FILES) $(CPU_DUT_FILE) $(PS1_DIRECTORY)/hdl/ps1_irq.sv $(PS1_DIRECTORY)/hdl/ps1_timers.sv \
		$(PS1_DIRECTORY)/hdl/ps1_spu.sv $(PS1_DIRECTORY)/hdl/ps1_spu_ram.sv $(PS1_DIRECTORY)/hdl/ps1_cdrom.sv $(PS1_DIRECTORY)/hdl/ps1_io.sv $(PS1_DIRECTORY)/hdl/ps1_gpu.sv \
		$(PS1_DIRECTORY)/hdl/ps1_vram.sv $(PS1_DIRECTORY)/hdl/ps1_gpu_scanout.sv \
		$(PS1_DIRECTORY)/hdl/ps1_cpu_coprocessor_2.sv \
		$(TRACE_MONITOR_FILE) $(TRACE_TB_FILE)

cpu_trace_tlb: cpu_trace_tlb_build
	$(PYTHON) $(PS1_DIRECTORY)/sw/tools/r3000_tlb_ref.py
	$(PYTHON) $(PS1_DIRECTORY)/sw/tools/run_cpu_trace.py --sim $(TLB_TRACE_DIR)/V$(TRACE_TB_NAME) \
		--build $(TLB_TRACE_DIR)/programs --wait-max $(CPU_TRACE_WAIT_MAX) --cross $(MIPS_CROSS) \
		--tlb --label cpu_trace_tlb \
		--directed $(addprefix $(PS1_DIRECTORY)/sw/cpu/,$(addsuffix .S,$(TLB_TRACE_TESTS)))

system_trace_build:
	$(VERILATOR) --binary --sv --timing --top-module $(SYSTEM_TB_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir obj_dir_$(SYSTEM_TB_NAME) -o V$(SYSTEM_TB_NAME) \
		$(VERILOG_HDL_FILES) $(PS1_HDL_FILES) $(TRACE_MONITOR_FILE) $(SYSTEM_TB_FILE)

system_trace: system_trace_build
	$(PYTHON) $(PS1_DIRECTORY)/sw/tools/run_cpu_trace.py --sim $(SYSTEM_SIM) \
		--build $(SYSTEM_BUILD) --cross $(MIPS_CROSS) --bios-file ps1_trace_bios.hex --label system_trace \
		--length $(CPU_TRACE_LENGTH) --seeds $(SYSTEM_TRACE_SEEDS) --gte-seeds $(SYSTEM_TRACE_GTE_SEEDS) --mem-seeds $(SYSTEM_TRACE_MEM_SEEDS) \
		--directed $(SYSTEM_TRACE_DIRECTED)

ddr_trace_build:
	$(VERILATOR) --binary --sv --timing --top-module $(SYSTEM_TB_NAME) +define+PS1_DDR \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir $(DDR_DIR) -o V$(SYSTEM_TB_NAME) \
		$(VERILOG_HDL_FILES) $(PS1_HDL_FILES) $(TRACE_MONITOR_FILE) $(DDR_MODEL_FILE) \
		$(SYSTEM_TB_FILE)

ddr_trace: ddr_trace_build
	$(PYTHON) $(PS1_DIRECTORY)/sw/tools/run_cpu_trace.py --sim $(DDR_SIM) \
		--build $(DDR_BUILD) --cross $(MIPS_CROSS) --bios-file ps1_trace_bios.hex --label ddr_trace \
		--max-cycles 8000000 --length $(CPU_TRACE_LENGTH) --seeds $(DDR_TRACE_SEEDS) --gte-seeds $(DDR_TRACE_GTE_SEEDS) --mem-seeds $(DDR_TRACE_MEM_SEEDS) \
		--directed $(DDR_TRACE_DIRECTED)

# The same on caches of BIG_CACHE_KB each, as the ZedBoard builds them (icache.S then checks
# that the BIOS's 4 KB flush reaches every line)
BIG_CACHE_KB ?= 32
DDR_BIG_DIR  := $(DDR_DIR)_big
ddr_trace_big_build:
	$(VERILATOR) --binary --sv --timing --top-module $(SYSTEM_TB_NAME) +define+PS1_DDR \
		+define+PS1_CACHE_KB=$(BIG_CACHE_KB) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir $(DDR_BIG_DIR) -o V$(SYSTEM_TB_NAME) \
		$(VERILOG_HDL_FILES) $(PS1_HDL_FILES) $(TRACE_MONITOR_FILE) $(DDR_MODEL_FILE) \
		$(SYSTEM_TB_FILE)

ddr_trace_big: ddr_trace_big_build
	$(PYTHON) $(PS1_DIRECTORY)/sw/tools/run_cpu_trace.py --sim $(DDR_BIG_DIR)/V$(SYSTEM_TB_NAME) \
		--build $(DDR_BIG_DIR)/programs --cross $(MIPS_CROSS) --bios-file ps1_trace_bios.hex --label ddr_trace_big \
		--max-cycles 8000000 --length $(CPU_TRACE_LENGTH) --seeds $(DDR_TRACE_SEEDS) --gte-seeds $(DDR_TRACE_GTE_SEEDS) \
		--directed $(DDR_TRACE_DIRECTED)

# Where the CPU's clocks go (FEAT-091): ps1_cpu_cycles in place of the trace monitor, on the DDR
# model. Runs as ddr_trace does; its +CYC_ plusargs are in hvl/ps1_cpu_cycles.sv
# CYC_VROWS: the rows ps1_vram_ddr's cache holds (a build directory for each)
CYC_VROWS ?= 256
# CYC_CACHE_KB: ps1_cpu's caches, KB each (4: the defaults)
CYC_CACHE_KB ?= 4
cpu_cycles_build:
	$(VERILATOR) --binary --sv --timing -O3 --top-module $(SYSTEM_TB_NAME) +define+PS1_DDR +define+PS1_CYCLES \
		+define+PS1_CYC_VROWS=$(CYC_VROWS) $(if $(filter-out 4,$(CYC_CACHE_KB)),+define+PS1_CACHE_KB=$(CYC_CACHE_KB)) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP -j $(VERILATOR_BUILD_JOBS) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir obj_dir_ps1_cpu_cycles$(if $(filter-out 256,$(CYC_VROWS)),_$(CYC_VROWS))$(if $(filter-out 4,$(CYC_CACHE_KB)),_c$(CYC_CACHE_KB)) -o Vps1_cpu_cycles \
		$(VERILOG_HDL_FILES) $(PS1_HDL_FILES) $(PS1_DIRECTORY)/hvl/ps1_cpu_cycles.sv $(DDR_MODEL_FILE) \
		$(SYSTEM_TB_FILE)

# An undriven signal anywhere under the top is an error (BUG-047: the peripheral stubs
# once left their acknowledgements and interrupt lines undriven)
top_lint:
	$(VERILATOR) --lint-only --sv --top-module ps1 -Wno-fatal -Wno-TIMESCALEMOD \
		-Wwarn-UNDRIVEN -Werror-UNDRIVEN \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		$(VERILOG_HDL_FILES) $(PS1_HDL_FILES)

clean:
	-rm -rf obj_dir_$(CPU_TB_NAME)
	-rm -rf obj_dir_$(MEMORY_TB_NAME)
	-rm -rf obj_dir_$(IO_TB_NAME)
	-rm -rf obj_dir_$(CDROM_TB_NAME)
	-rm -rf $(CDROM_SYS_DIR)
	-rm -rf $(MDEC_SYS_DIR) obj_dir_ps1_mdec_tb obj_dir_ps1_gpu_scanout_tb obj_dir_ps1_perf_tb obj_dir_ps1_ddr_tb obj_dir_ps1_ddr_tb_fast obj_dir_ps1_ddr_tb_small obj_dir_ps1_gpu_wait_tb
	-rm -rf obj_dir_$(TRACE_TB_NAME)
	-rm -rf obj_dir_$(SYSTEM_TB_NAME)
	-rm -rf $(DDR_DIR)
