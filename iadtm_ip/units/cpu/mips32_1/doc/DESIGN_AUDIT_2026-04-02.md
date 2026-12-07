# MIPS32-i Design Audit Report
**Date:** 2026-04-02
**Auditor:** Claude Code
**Design:** mips32_i (5-Stage Pipelined MIPS32 Integer CPU)

> **Status (checked 2026-12-07):** a historical report; every finding is resolved. The ALU
> instance is `u_fixed_point_add_subtract`, the ADD zero flag is `~|gpr_c_dat`, and LUI has
> its own EX write-back path (`ex_lui`). The core's current state is in the
> [mips32_1 README](../README.md).

---

## Executive Summary

A comprehensive design examination of the mips32_i CPU identified **2 critical/high-priority issues**:

1. **CRITICAL:** Compilation-blocking module instance name mismatch
2. **HIGH:** Zero-flag computation bug in ADD instruction

Both issues have been documented in the README.md with detailed fix descriptions. The design otherwise exhibits good architectural practices with proper pipeline stage separation, hazard detection, and UVM-based verification infrastructure.

---

## Issues Identified

### 1. CRITICAL — Residual CamelCase Instance Name in ALU

**Severity:** BLOCKER (prevents compilation)
**File:** `alu/hdl/alu_add_subtract.sv:264`
**Category:** Naming Convention Violation

**Description:**

The instantiation of the `fixed_point_add_subtract` module uses camelCase (`u_FixedPointAddSubtract`), while the actual module file was converted to snake_case during the prior design refactoring (Revisions 2.2–2.5). This mismatch causes a "module not found" compilation error.

**Root Cause:**

During the comprehensive snake_case conversion of the math library (Rev 2.5), the module file was renamed from `FixedPointAddSubtract.sv` to `fixed_point_add_subtract.sv`, but this particular instantiation in the ALU was not updated. All other instantiations in the codebase appear to use the correct snake_case naming.

**Current Code (Line 264):**
```systemverilog
u_FixedPointAddSubtract
#(  .D              ( D               ),
    .TOP            ( "ripple_carry_add"))
(   .subtract       ( subtract       ),
    ...
);
```

**Fix:**
```systemverilog
u_fixed_point_add_subtract
#(  .D              ( D               ),
    .TOP            ( "ripple_carry_add"))
(   .subtract       ( subtract       ),
    ...
);
```

**Impact:**
- Blocks any compilation/simulation of the mips32_i design
- Affects all designs that instantiate the ALU module

**Priority:** Resolve immediately before proceeding with verification.

---

### 2. HIGH — Zero Flag Computation Bug in ADD Instruction

**Severity:** FUNCTIONAL BUG
**File:** `alu/hdl/alu_add_subtract.sv:109`
**Category:** Operator Precedence Error

**Description:**

The zero flag for the ADD (signed addition with overflow) instruction is computed incorrectly due to SystemVerilog operator precedence:

**Current Code (Line 109):**
```systemverilog
{gpr_o_val, gpr_z_val} = {1'(co), 1'(|gpr_c_dat == 1'b0)};
```

**Problem:**

The expression `|gpr_c_dat == 1'b0` is parsed as `|(gpr_c_dat == 1'b0)` due to comparison operators having higher precedence than bitwise OR. The steps:

1. `gpr_c_dat == 1'b0` compares a 32-bit value to a 1-bit value
2. SystemVerilog implicitly coerces `gpr_c_dat` to 1 bit during the comparison
3. This produces a 1-bit result: `1'b1` if equal, `1'b0` otherwise
4. The unary OR of a 1-bit value is a no-op, returning the same bit
5. The zero flag is therefore only asserted if `gpr_c_dat` happens to compare equal to 1'b0, **not when the full 32-bit result is zero**

**Inconsistency:**

All other ADD/SUB variants in the same module correctly compute the zero flag:

| Instruction | Line | Code | Correct? |
|-------------|------|------|----------|
| ADD | 109 | `1'(\|gpr_c_dat == 1'b0)` | ❌ BUG |
| ADDI | 136 | `c == 32'd0` | ✓ |
| ADDIU | 160 | `c == 32'd0` | ✓ |
| ADDU | 185 | `c == 32'd0` | ✓ |
| SUB | 212 | `c == 32'd0` | ✓ |
| SUBU | 237 | `c == 32'd0` | ✓ |

**Fix (Two equivalent solutions):**

**Option A** (explicit all-zeros comparison):
```systemverilog
{gpr_o_val, gpr_z_val} = {1'(co), (gpr_c_dat == {D{1'b0}})};
```

**Option B** (NOR reduction):
```systemverilog
{gpr_o_val, gpr_z_val} = {1'(co), ~|gpr_c_dat};
```

**Impact:**
- ADD result zero-flag detection fails for most non-zero values
- Any code using ADD (vs. ADDU) that depends on the zero flag will exhibit incorrect program behavior
- Load/store address calculations and other ALU operations depending on the zero flag may execute incorrectly

**Test Case to Detect Bug:**
```assembly
ADD $1, $0, $0     # $1 = 0 + 0 = 0 (should set ZF)
ADD $2, $1, $0     # $2 = 0 + 0 = 0 (should set ZF)
ADD $3, $1, $3     # $3 = 0 + ? = ? (should set ZF only if $3=0)
```

---

## Verification Infrastructure Assessment

**Positive findings:**

1. **UVM Testbench Structure:** Well-organized with dedicated module testbenches (ALU, PC, decoder, registers, memory)
2. **Pipeline Control:** Proper stall/flush signaling with hazard detection and forwarding
3. **Hazard Resolution:** EX→RD forwarding + write-before-read bypass cover the full 2-instruction RAW window
4. **Branch Condition Logic:** Correctly implemented with forwarded operands (Rev 2.8)

**Recommendations:**

1. **Priority:** Add dedicated unit tests for ADD instruction zero flag output
2. **Range:** Extend zero-flag verifications to all variants (ADDU, SUB, SUBU)
3. **Coverage:** Add cross-module scoreboards that flag unexpected instruction/flag patterns
4. **Regression:** Create a comprehensive instruction regression suite covering all ALU operations

---

## Additional Observations

### Snake_Case Naming Conventions

The project successfully converted to snake_case across ~90 HDL/HVL files (Rev 2.2–2.5). The single residual camelCase instance suggests the conversion was nearly complete but one file was missed. **Recommendation:** Search entire codebase for any remaining camelCase module instance names to prevent similar issues.

### LUI Instruction Not Implemented

The LUI (Load Upper Immediate) instruction is not integrated into the active ALU hierarchy. This remains a MEDIUM-priority limitation and should be considered for future work, as LUI is one of the most frequently used MIPS instructions in real programs.

### Documentation Quality

The README.md maintains excellent revision history and issue documentation practices. The audit findings have been added to Rev 2.9.

---

## Summary of Changes

**README.md updates:**
- Updated Overview status to highlight compilation blocker
- Added CRITICAL issue section at top of Known Issues
- Enhanced HIGH issue description with detailed root-cause analysis
- Added Rev 2.9 entry to Revision History

**Documentation files:**
- This audit report created in `doc/DESIGN_AUDIT_2026-04-02.md`

**Code Changes Required:**
1. Fix instance name in `alu/hdl/alu_add_subtract.sv:264`
2. Fix zero flag computation in `alu/hdl/alu_add_subtract.sv:109`

---

## Next Steps

1. **Immediate:** Fix the compilation-blocking instance name (CRITICAL)
2. **Short-term:** Fix ADD zero-flag bug and add unit tests (HIGH)
3. **Medium-term:** Implement comprehensive ALU operation regression tests
4. **Long-term:** Consider implementing LUI instruction integration in the active ALU hierarchy

---

**Report Generated:** 2026-04-02
**Status:** Issues Documented, Fixes Pending Implementation
