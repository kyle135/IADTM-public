# Author: Kyle D. Gilsdorf

#------------------------------------------------------------------------------
# IADTM IP - Top-Level Makefile
#------------------------------------------------------------------------------
# This Makefile provides help and navigation across all IP units.
# To build or simulate a specific unit, run make from its directory.
#------------------------------------------------------------------------------

.PHONY: help list-units contract markdown-links sanity apb-lint librelane-list librelane-prepare \
        regression regression-list

help:
	@echo "IADTM IP Build System"
	@echo "====================="
	@echo ""
	@echo "Usage: cd units/<IP>/<Unit> && make <target>"
	@echo ""
	@echo "Targets (per unit):"
	@echo "  clean              - Remove build artifacts"
	@echo "  xilinx_all         - Xilinx Vivado simulation"
	@echo "  questa_all         - QuestaSim simulation"
	@echo "  verilator_all      - Verilator simulation (the unit testbenches)"
	@echo "  librelane_prepare  - Elaborate HDL and generate LibreLane config"
	@echo "  librelane_synth    - Run through LibreLane synthesis"
	@echo "  librelane          - Run the full LibreLane ASIC flow"
	@echo "  synthesize_design  - Alias for librelane_synth"
	@echo "  layout             - Alias for librelane"
	@echo "  xilinx_synth       - Xilinx Vivado synthesis"
	@echo "  altera_synth       - Altera Quartus synthesis"
	@echo "  fpga_synth         - Both FPGA syntheses"
	@echo ""
	@echo "Targets (top-level):"
	@echo "  regression         - Run every unit and board bench, compare with tools/regression_baseline.tsv"
	@echo "                       (REGRESSION_ARGS='-j 6 --only <regex> --update-baseline ...')"
	@echo "  regression-list    - List the benches the regression runs"
	@echo "  librelane-list     - List units exposing the shared LibreLane flow"
	@echo "  librelane-prepare  - Prepare every unit for LibreLane"
	@echo "  apb-lint           - Verilator lint gate for APB wrappers"
	@echo "  contract           - Verify per-unit directory shape"
	@echo "  markdown-links     - Verify repository-local Markdown paths and anchors"
	@echo "  sanity             - General sanity checks"
	@echo ""
	@echo "Run 'make list-units' to see all available units."

list-units:
	@echo "Available IP Units:"
	@echo "-------------------"
	@find units -name Makefile -not -empty | sort | sed 's|/Makefile||; s|units/|  |'

sanity:
	@bash tools/check_sanity.sh

contract:
	@bash tools/check_unit_contract.sh

markdown-links:
	@python3 tools/check_markdown_links.py

apb-lint:
	@bash tools/check_apb_verilator_lint.sh

regression:
	@python3 tools/run_regression.py $(REGRESSION_ARGS)

regression-list:
	@python3 tools/run_regression.py --list

librelane-list:
	@bash run_librelane_units.sh --list-only

librelane-prepare:
	@bash run_librelane_units.sh --target librelane_prepare
