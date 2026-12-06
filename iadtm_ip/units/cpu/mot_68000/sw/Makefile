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
VASM          := $(if $(wildcard bin/vasmm68k_mot),bin/vasm,$(VASM_BUILT))
VASM_URL      ?= http://phoenix.owl.de/tags/vasm2_0f.tar.gz
VASM_EXPECTED ?= vasm 2.0f

.PHONY: all tools regression ce directed functional system clean distclean

all: regression

# Build vasm from source into the ignored tools/ directory, and warn if it isn't the
# version the suite was validated with.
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

# The same suite with the core's clock enable pulsing: i_ce rises twice every
# CE_PERIOD clocks (7, the Mega Drive's MCLK/7, gives gaps of 3 and 4). Every result
# must match the regression above.
CE_PERIOD ?= 7
ce: $(VASM)
	$(PYTHON) run_regression.py --vasm $(VASM) --plusarg +CE_PERIOD=$(CE_PERIOD)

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
