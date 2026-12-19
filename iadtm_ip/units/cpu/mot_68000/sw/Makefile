# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# mot_68000 software flow (Gate 10): assemble self-checking 68000 test programs
# with vasm and run them on hvl/mot_68000_program_tb.sv. See README.md.
#------------------------------------------------------------------------------
PYTHON        ?= python3
TOOLS_DIR     := tools
VASM_DIR      := $(TOOLS_DIR)/vasm
VASM_BUILT    := $(VASM_DIR)/vasmm68k_mot
# vasm 2.0f is not checked in: bin/vasm builds it into tools/ on first use (see
# bin/VASM_LICENSE.txt), or run `make tools`.
VASM          := bin/vasm
# Tried in order; the archive must have VASM_SHA256. The author's links went dead in
# December 2026, so the Internet Archive's copy of the same file is the fallback.
VASM_URL      ?= http://phoenix.owl.de/tags/vasm2_0f.tar.gz \
                 https://web.archive.org/web/2026id_/http://sun.hasenbraten.de/vasm/release/vasm.tar.gz
VASM_SHA256   ?= c84b2de1cbb87831795fe64a85c5d9a7002a766e3a7c30b0a2d7d5e99d878f49
VASM_EXPECTED ?= vasm 2.0f

.PHONY: all tools regression ce directed functional system clean distclean

all: regression

# Build vasm from source into the ignored tools/ directory, and warn if it isn't the
# version the suite was validated with.
tools: $(VASM_BUILT)

$(VASM_BUILT):
	@mkdir -p $(TOOLS_DIR)
	@for u in $(VASM_URL); do \
	  echo "vasm: fetching $$u"; \
	  if curl -sSfL -o $(TOOLS_DIR)/vasm.tar.gz "$$u" && \
	     echo "$(VASM_SHA256)  $(TOOLS_DIR)/vasm.tar.gz" | sha256sum -c --quiet -; then exit 0; fi; \
	  rm -f $(TOOLS_DIR)/vasm.tar.gz; \
	done; echo "ERROR: no VASM_URL gave the vasm archive" >&2; exit 1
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
