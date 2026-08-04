
#------------------------------------------------------------------------------
# IADTM IP - Top-Level Makefile
#------------------------------------------------------------------------------
# This Makefile provides help and navigation across all IP units.
# To build or simulate a specific unit, run make from its directory.
#------------------------------------------------------------------------------

.PHONY: help list-units contract sanity apb-lint orfs-survey synth-check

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
	@echo "  synthesize_design  - Yosys synthesis (generic / FPGA)"
	@echo "  orfs_synth         - Yosys synth against an ORFS PDK liberty"
	@echo ""
	@echo "Targets (top-level):"
	@echo "  orfs-survey        - Run orfs_synth on every unit, write CSV rollup"
	@echo "  synth-check        - Verify README §9.3 tables match live ORFS logs"
	@echo "  apb-lint           - Verilator lint gate for APB wrappers"
	@echo "  contract           - Verify per-unit directory shape"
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

apb-lint:
	@bash tools/check_apb_verilator_lint.sh

# Layer-1 OpenROAD-flow sweep. Source /NAS/tools/openroad/env.sh first
# (or rely on the script to source it). Override platform with ORFS_PLATFORM.
orfs-survey:
	@bash tools/orfs_survey.sh

# Verify every unit's README §9.3 (Total cells / Total FFs) tracks its
# live <top>_orfs_synth.log. Known-violator allowlist:
#   tools/unit_contract_baseline/missing_orfs_synth_section.txt
synth-check:
	@bash tools/check_synth_freshness.sh