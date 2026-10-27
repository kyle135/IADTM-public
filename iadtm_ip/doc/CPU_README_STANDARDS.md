# CPU README Standards

This document defines de-facto required sections for CPU documentation under `iadtm_ip/units/cpu/**/README.md`.

## Scope

Required (must comply):

- All CPU README files under `iadtm_ip/units/cpu/**/README.md`.

Special rule for software toolchain documentation:

- Top-level CPU README files must contain compiler-chain install and availability guidance:
	- `iadtm_ip/units/cpu/mips32_1/README.md`
	- `iadtm_ip/units/cpu/mips32_1x2/README.md`
	- `iadtm_ip/units/cpu/mos_6502/README.md`
	- `iadtm_ip/units/cpu/zil_z80/README.md`

- Submodule CPU README files (for example `.../instruction_memory/README.md`, `.../coprocessor_0/README.md`, `.../sw/README.md`) must not duplicate install/availability sections.

## De-Facto Required Section: Software Tools Installation

Only top-level CPU README files shall include a **Software Tools Installation** subsection under:

- `## 8. Verification`
- `### 8.3 How to Run`

Required content for that subsection:

1. Install commands for required host tools.
2. Explicit list of required EDA/software toolchain components.
3. Path guidance when a vendor tool is not typically in the default shell `PATH`.
4. A short verification block (for example `tool --version`) to confirm the setup.

## Minimum Pattern

Use this structure in each top-level CPU README:

```markdown
### 8.3 How to Run

#### Software Tools Installation

<install commands>

<tool availability checks>

<run commands>
```

## Notes

- Keep installation steps specific to the CPU flow (for example Vivado vs Verilator vs SDCC).
- Keep installation steps specific to the CPU's software compiler chain and runtime tooling.
- Keep commands copy/paste ready.
- If multiple host OSes are supported, include one primary path and clearly label alternatives.
- In submodule README files, replace duplicated installation text with a short reference to the top-level CPU README when needed.

## Baseline Scan (2026-06-26)

Top-level CPU README compliance:

- `mips32_1/README.md`: compliant
- `mips32_1x2/README.md`: compliant
- `mos_6502/README.md`: compliant
- `z80/README.md`: compliant

Submodule README compliance:

- compliant for all current CPU submodule README files (no duplicated software install/availability sections).