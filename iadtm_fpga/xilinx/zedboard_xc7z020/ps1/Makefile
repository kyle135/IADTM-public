#----------------------------------------------------------------------------------------
# The PS1 on the ZedBoard (Zynq-7000 XC7Z020): CPU, GPU and SPU in the PL, with main RAM,
# BIOS and sound RAM in the PS DDR (S_AXI_HP0). Vivado non-project flow.
#
#   make demo       the demo program (sw/ps1_zed_demo.S) as build/ps1_zed_demo.bin
#   make sim        Verilator: the whole top with a modelled DDR (random latency); one VGA
#                   frame to build/sim/frame.ppm (and .png), the SPU's samples to
#                   build/sim/audio.wav. SIM_ARGS adds plusargs, as +PAD1=010
#   make bit        synthesis, place and route, bitstream (timing must be met)
#   make program    ps7_init (the DDR), the demo into the DDR as the BIOS, the bitstream,
#                   over the J17 USB-JTAG port (xsdb, ../tcl/ps7_program.tcl)
#
# The console is iadtm_ip/units/consoles/ps1 (ps1 with EXT_MEM = 1, and ps1_ddr); the PS7
# wrapper and the xsdb script are the ZedBoard's shared ones (../hdl, ../tcl).
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
DEMO_ROOT  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(DEMO_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
ZED_ROOT   := $(abspath $(DEMO_ROOT)/..)
BUILD_DIR  := $(DEMO_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
include $(IP_ROOT)/units/consoles/ps1/inc/ps1_filelist.mk
.DEFAULT_GOAL := bit

VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
XSDB       ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT   ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
PART       := xc7z020clg484-1
TOP        := ps1_zedboard_top
TB_TOP     := ps1_zedboard_tb
XDC        := $(DEMO_ROOT)/syn/ps1_zedboard.xdc
HW_SERVER  ?= localhost:3121
MIPS_CROSS ?= mips-linux-gnu-
BIOS_ADDR  := 0x01200000

PS1_DIR := $(IP_ROOT)/units/consoles/ps1
# The PS1 without the on-chip RAM and BIOS (EXT_MEM = 1 leaves them out)
PS1_SOURCES := $(filter-out %/ps1_ram.sv %/ps1_bios.sv,$(PS1_HDL_FILES))
SOURCES := \
	$(ALL_VERILOG_HDL_FILES) $(PS1_SOURCES) \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(ZED_ROOT)/hdl/zedboard_volume.sv \
	$(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(ZED_ROOT)/hdl/zedboard_usb_pad.sv \
	$(DEMO_ROOT)/hdl/ps1_zedboard_clk.sv \
	$(ZED_ROOT)/hdl/zedboard_ps7_hp0.sv \
	$(DEMO_ROOT)/hdl/ps1_zedboard_top.sv
# The bench: the PS7 replaced by the AXI memory model
SIM_SOURCES := $(filter-out %/zedboard_ps7_hp0.sv,$(SOURCES)) \
	$(PS1_DIR)/hvl/ps1_axi_mem_model.sv $(DEMO_ROOT)/hvl/zedboard_ps7_hp0_model.sv \
	$(DEMO_ROOT)/hvl/$(TB_TOP).sv
INCLUDES := $(ALL_VERILOG_INCLUDE)

BIT     := $(BUILD_DIR)/$(TOP)/$(TOP).bit
DEMO    := $(BUILD_DIR)/ps1_zed_demo
SIM_DIR := $(BUILD_DIR)/sim

.PHONY: demo sim bit program clean

# The host's C preprocessor, then the cross assembler and linker (no MIPS gcc needed)
demo:
	mkdir -p $(BUILD_DIR)
	$${HOST_CPP_CC:-gcc} -E -P -x assembler-with-cpp -o $(DEMO).s $(DEMO_ROOT)/sw/ps1_zed_demo.S
	$(MIPS_CROSS)as -EL -march=r3000 -mfp32 -msoft-float -mabi=32 -o $(DEMO).o $(DEMO).s
	$(MIPS_CROSS)ld -EL -Ttext=0xBFC00000 -e _start --build-id=none -o $(DEMO).elf $(DEMO).o
	$(MIPS_CROSS)objcopy -O binary -j .text $(DEMO).elf $(DEMO).bin
	$(MIPS_CROSS)objdump -d $(DEMO).elf > $(DEMO).lst
	python3 -c 'import sys; d = open(sys.argv[1], "rb").read(); d += bytes(-len(d) % 8); \
		open(sys.argv[2], "w").write("".join("%016x\n" % int.from_bytes(d[i:i+8], "little") \
		for i in range(0, len(d), 8)))' $(DEMO).bin $(DEMO).hex

sim: demo
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --binary --sv --timing -O2 -Wno-fatal -Wno-TIMESCALEMOD -j 8 \
		--top-module $(TB_TOP) --Mdir $(SIM_DIR)/obj_dir $(addprefix -I,$(INCLUDES)) \
		$(SIM_SOURCES) > $(SIM_DIR)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(SIM_DIR)/build.log; exit 1; }
	set -o pipefail; cd $(SIM_DIR) && ./obj_dir/V$(TB_TOP) +BIOS_HEX=$(DEMO).hex \
		+FRAME=frame.ppm +AUDIO=audio.txt $(SIM_ARGS) | tee sim.log
	@grep -q '^PASS' $(SIM_DIR)/sim.log
	python3 -c 'import sys, wave, struct; \
		s = [tuple(map(int, l.split())) for l in open(sys.argv[1])]; \
		w = wave.open(sys.argv[2], "wb"); w.setnchannels(2); w.setsampwidth(2); \
		w.setframerate(44081); w.writeframes(b"".join(struct.pack("<hh", *x) for x in s))' \
		$(SIM_DIR)/audio.txt $(SIM_DIR)/audio.wav
	-python3 -c 'from PIL import Image; Image.open("$(SIM_DIR)/frame.ppm").save("$(SIM_DIR)/frame.png")'

bit:
	mkdir -p $(BUILD_DIR)/$(TOP)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(INCLUDES) > $(BUILD_DIR)/includes.f
	cd $(BUILD_DIR)/$(TOP) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) XILINX_VIVADO

# ps7_init first (the PS1's memories are in the PS DDR), the demo written to the BIOS's
# place, then the bitstream, then ps7_post_config
program: demo
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) $(DEMO).bin@$(BIOS_ADDR)

clean:
	rm -rf $(BUILD_DIR)
