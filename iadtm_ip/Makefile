
#------------------------------------------------------------------------------
# IADTM IP - Top-Level Makefile
#------------------------------------------------------------------------------
# This Makefile provides help and navigation across all IP units.
# To build or simulate a specific unit, run make from its directory.
#------------------------------------------------------------------------------

.PHONY: help list-units contract sanity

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
	@echo "  iverilog_all       - iVerilog simulation"
	@echo "  synthesize_design  - Yosys synthesis"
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