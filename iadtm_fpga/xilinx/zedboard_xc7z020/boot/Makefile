# Author: Kyle D. Gilsdorf
# BOOT.BIN for the ZedBoard's own SD slot (J12): a console that uses the PS DDR starts at
# power-up, with no PC (FEAT-084). It does what tcl/ps7_program.tcl does over JTAG.
#   make fsbl                      the first-stage boot loader only -> ../build/boot/fsbl.elf
#   make image BIT=<bitstream> OUT=<BOOT.BIN> [IMAGES="<file>@<hexaddr> ..."] [APP=<elf>]
#                                  the consoles' own "make boot" calls this
# The loader is AMD's Zynq FSBL with its drivers, compiled from the sources Vivado ships
# (data/embeddedsw), with the ZedBoard's ps7_init.c from beside the ps7_init.tcl that the
# Makefiles use. Nothing of AMD's is copied into this repository. See README.md.
SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c
.DEFAULT_GOAL := fsbl

BOOT_ROOT  := $(realpath $(dir $(realpath $(lastword $(MAKEFILE_LIST)))))
ZED_ROOT   := $(realpath $(BOOT_ROOT)/..)
IP_ROOT    := $(realpath $(BOOT_ROOT)/../../../../iadtm_ip)
BUILD_DIR  := $(ZED_ROOT)/build/boot

include $(IP_ROOT)/inc/tools.mk

BOOTGEN    ?= $(XILINX_VIVADO_HOME)/bin/bootgen
EMBEDDEDSW ?= $(XILINX_VIVADO_HOME)/data/embeddedsw
SDT        := $(EMBEDDEDSW)/sample_sdt/zed/sdt
FSBL_SRC   := $(EMBEDDEDSW)/lib/sw_apps/zynq_fsbl/src
FSBL_MISC  := $(EMBEDDEDSW)/lib/sw_apps/zynq_fsbl/misc
# Vivado ships several versions of each: the newest
newest      = $(lastword $(shell ls -dv $(EMBEDDEDSW)/$(1)_v[0-9]*_[0-9]* 2>/dev/null))
STANDALONE := $(call newest,lib/bsp/standalone)/src
XILFFS     := $(call newest,lib/sw_services/xilffs)/src
DRIVERS    := $(foreach d,devcfg qspips scugic sdps uartps,$(call newest,XilinxProcessorIPLib/drivers/$(d))/src)

# The bare-metal ARM GCC and newlib. ARM_HOME holds Ubuntu's packages unpacked without root;
# with the packages installed, ARM_HOME= (empty) finds them under /usr.
ARM_HOME   ?= /NAS/tools/arm-none-eabi/14.2
ARM_CROSS  ?= $(ARM_HOME)/usr/bin/arm-none-eabi-
CPU_FLAGS  := -mcpu=cortex-a9 -mfpu=vfpv3 -mfloat-abi=hard
NEWLIB_LIB  = $(ARM_HOME)/usr/lib/arm-none-eabi/newlib/$(shell $(ARM_CROSS)gcc $(CPU_FLAGS) -print-multi-directory)

# FSBL_DEBUG=1: every step on the USB UART (J14, 115200 8N1); 0: a silent loader
FSBL_DEBUG ?= 1
INCLUDES   := $(FSBL_SRC) $(SDT) $(STANDALONE)/common $(STANDALONE)/arm/common \
	$(STANDALONE)/arm/common/gcc $(STANDALONE)/arm/cortexa9 $(STANDALONE)/arm/cortexa9/gcc \
	$(XILFFS)/include $(DRIVERS) $(FSBL_MISC)/zed
CFLAGS     := $(CPU_FLAGS) -Os -g -ffunction-sections -fdata-sections -w \
	$(if $(filter 1,$(FSBL_DEBUG)),-DFSBL_DEBUG_INFO) \
	-isystem $(ARM_HOME)/usr/include/newlib $(addprefix -I,$(INCLUDES))
SOURCES    := $(filter-out %/rsa.c,$(wildcard $(FSBL_SRC)/*.c $(FSBL_SRC)/*.S)) $(SDT)/ps7_init.c \
	$(FSBL_MISC)/zed/inbyte.c $(FSBL_MISC)/zed/outbyte.c \
	$(filter-out %/inbyte.c %/outbyte.c,$(wildcard $(STANDALONE)/common/*.c)) \
	$(wildcard $(STANDALONE)/arm/common/*.c $(STANDALONE)/arm/common/gcc/*.c) \
	$(wildcard $(STANDALONE)/arm/cortexa9/*.c $(STANDALONE)/arm/cortexa9/gcc/*.S) \
	$(wildcard $(XILFFS)/*.c $(addsuffix /*.c,$(DRIVERS)))
FSBL       := $(BUILD_DIR)/fsbl.elf
OBJ_DIR    := $(BUILD_DIR)/obj
OBJECTS    := $(patsubst %,$(OBJ_DIR)/%.o,$(notdir $(SOURCES)))

.PHONY: fsbl image

fsbl: $(FSBL)

# A rule per source and no vpath: the tree has other files with the same names (ps7_init.c)
define compile
$(OBJ_DIR)/$(notdir $(1)).o: $(1) $(BOOT_ROOT)/Makefile
	@mkdir -p $(OBJ_DIR)
	$$(ARM_CROSS)gcc $$(CFLAGS) -c $$< -o $$@
endef
$(foreach s,$(SOURCES),$(eval $(call compile,$(s))))
$(if $(filter-out $(words $(SOURCES)),$(words $(sort $(OBJECTS)))),$(error Two FSBL sources with one name))

comma     := ,
link_fsbl  = $(ARM_CROSS)gcc $(CPU_FLAGS) -specs=$(FSBL_MISC)/Xilinx.spec -Wl,--gc-sections \
	-Wl,-T,$(FSBL_SRC)/lscript.ld -Wl,-Map,$(basename $@).map -L$(NEWLIB_LIB) -o $@ $(1)
$(FSBL): $(OBJECTS)
	$(call link_fsbl,$(OBJECTS))
	$(ARM_CROSS)size $@

# BIT, OUT and IMAGES from the caller; the DDR files' addresses as for tcl/ps7_program.tcl
image: $(FSBL)
	@test -n "$(BIT)" && test -n "$(OUT)" || { echo 'usage: make image BIT=<bitstream> OUT=<BOOT.BIN> [IMAGES="<file>@<hexaddr> ..."]'; exit 2; }
	python3 $(BOOT_ROOT)/zedboard_boot_image.py --bootgen $(BOOTGEN) $(if $(APP),--app "$(APP)") $(FSBL) "$(BIT)" "$(OUT)" $(IMAGES)

#----------------------------------------------------------------------------------------
# Checks without a board
#   make ps7_check        the FSBL sets the PS up exactly as ps7_init.tcl does over JTAG
#   make qemu_check       the FSBL boots a card image in QEMU (BIT and IMAGES as for image;
#                         BIT is needed; by default two random DDR files)
#----------------------------------------------------------------------------------------
QEMU_ARM   ?= $(firstword $(wildcard /NAS/tools/arm-none-eabi/qemu-10.2.1/usr/bin/qemu-system-arm) qemu-system-arm)
MTOOLS     ?= $(ARM_HOME)/usr/bin/
QEMU_DIR   := $(BUILD_DIR)/qemu
QEMU_FSBL  := $(QEMU_DIR)/fsbl.elf
QEMU_OBJS  := $(filter-out %/ps7_init.c.o,$(OBJECTS)) $(QEMU_DIR)/ps7_init.c.o $(QEMU_DIR)/qemu_pcap.c.o
# QEMU has no DDR controller: the FSBL for it does not wait for the DCI (F8000B74h) and for
# the controller (F8006054h), which would never be ready.
# Nor has it a PL: qemu_pcap.c takes the place of the last step of the bitstream, into the
# PCAP. Nothing else differs.
$(QEMU_DIR)/ps7_init.c.o: $(SDT)/ps7_init.c $(BOOT_ROOT)/Makefile
	@mkdir -p $(QEMU_DIR)
	sed -E '/EMIT_MASKPOLL\(0[Xx]F800(0B74|6054)/d' $< > $(QEMU_DIR)/ps7_init.c
	test $$(diff $< $(QEMU_DIR)/ps7_init.c | grep -c '^<') = 6
	$(ARM_CROSS)gcc $(CFLAGS) -c $(QEMU_DIR)/ps7_init.c -o $@
$(QEMU_DIR)/qemu_pcap.c.o: $(BOOT_ROOT)/qemu_pcap.c $(BOOT_ROOT)/Makefile
	@mkdir -p $(QEMU_DIR)
	$(ARM_CROSS)gcc $(CFLAGS) -c $< -o $@
$(QEMU_FSBL): $(QEMU_OBJS)
	$(call link_fsbl,-Wl$(comma)--wrap=PcapLoadPartition $(QEMU_OBJS))

.PHONY: ps7_check qemu_check qemu_fsbl
qemu_fsbl: $(QEMU_FSBL)
ps7_check:
	python3 $(BOOT_ROOT)/zedboard_boot_check.py ps7 $(SDT)/ps7_init.c $(SDT)/ps7_init.tcl

qemu_check: $(FSBL) $(QEMU_FSBL)
	head -c 70001 /dev/urandom > $(QEMU_DIR)/a.bin
	head -c 3000000 /dev/urandom > $(QEMU_DIR)/b.bin
	python3 $(BOOT_ROOT)/zedboard_boot_image.py --bootgen $(BOOTGEN) $(FSBL) "$(or $(BIT),$(error BIT=<bitstream> needed))" \
		$(QEMU_DIR)/BOOT.BIN $(or $(IMAGES),$(QEMU_DIR)/a.bin@0x01200000 $(QEMU_DIR)/b.bin@0x10000000)
	python3 $(BOOT_ROOT)/zedboard_boot_check.py qemu $(QEMU_ARM) "$(MTOOLS)" $(QEMU_FSBL) $(QEMU_DIR)/BOOT.BIN \
		$(QEMU_DIR) $(or $(IMAGES),$(QEMU_DIR)/a.bin@0x01200000 $(QEMU_DIR)/b.bin@0x10000000)
