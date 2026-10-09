#------------------------------------------------------------------------------
# mot_68000 software flow (Gate 10): assemble self-checking 68000 test programs
# with vasm and run them on hvl/mot_68000_program_tb.sv. See README.md.
#------------------------------------------------------------------------------
PYTHON        ?= python3
TOOLS_DIR     := tools
VASM_DIR      := $(TOOLS_DIR)/vasm
VASM_BUILT    := $(VASM_DIR)/vasmm68k_mot
# The checked-in vasm 2.0f (bin/, see bin/VASM_LICENSE.txt) is used when present;
# otherwise `make tools` builds it from source.
VASM          := $(if $(wildcard bin/vasmm68k_mot),bin/vasmm68k_mot,$(VASM_BUILT))
VASM_URL      ?= http://sun.hasenbraten.de/vasm/release/vasm.tar.gz
VASM_EXPECTED ?= vasm 2.0f

.PHONY: all tools regression directed functional system clean distclean

all: regression

# Build vasm from source into the ignored tools/ directory. Only the latest
# release is published; warn if it isn't the version the suite was validated with.
tools: $(VASM_BUILT)

$(VASM_BUILT):
	@mkdir -p $(TOOLS_DIR)
	curl -sSfL -o $(TOOLS_DIR)/vasm.tar.gz $(VASM_URL)
	tar -xzf $(TOOLS_DIR)/vasm.tar.gz -C $(TOOLS_DIR)
	$(MAKE) -C $(VASM_DIR) CPU=m68k SYNTAX=mot > $(TOOLS_DIR)/vasm_build.log 2>&1
	@$(VASM_BUILT) -v 2>&1 | head -1 | grep -q "$(VASM_EXPECTED)" || \
	  echo "WARNING: built '$$($(VASM_BUILT) -v 2>&1 | head -1)'; the suite was validated with '$(VASM_EXPECTED)'"

# Every directed test, then the functional test (all of them in one program) with
# no wait states, with wait states, and under bus-arbitration noise.
regression: $(VASM)
	$(PYTHON) run_regression.py --vasm $(VASM)

directed: $(VASM)
	$(PYTHON) run_regression.py --vasm $(VASM) --directed-only

functional: $(VASM)
	$(PYTHON) run_regression.py --vasm $(VASM) --functional-only

# Gate 12: the system programs (system/*.s, built for the system map of
# hdl/mot_68000_system.sv) as $readmemh images in out/.
SYSTEM_PROGRAMS := sys_smoke sys_primes
system: $(addprefix out/,$(addsuffix .hex,$(SYSTEM_PROGRAMS)))

out/%.hex: system/%.s system/sys_head.inc mkhex.py $(VASM)
	@mkdir -p out
	$(VASM) -Fbin -m68000 -no-opt -quiet -I system -L out/$*.lst -o out/$*.bin $<
	$(PYTHON) mkhex.py out/$*.bin $@

clean:
	rm -rf out __pycache__

distclean: clean
	rm -rf $(TOOLS_DIR)
