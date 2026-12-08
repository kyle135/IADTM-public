//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        math_common_pkg.sv
//  Package:     math_common_pkg
//  Description:
//      clog2(): a drop-in replacement for the built-in $clog2() system function
//      (ceiling of log base 2), for targets whose Verilog parser does not
//      implement it - notably Xilinx XST 14.7, which rejects $clog2 outright
//      (confirmed: it fails to parse even a minimal `localparam x = $clog2(n);`
//      standalone test, not just in specific usage contexts). $clog2 itself is
//      ordinary IEEE Verilog-2005/SystemVerilog syntax, not an SV-only
//      construct, so sv2v correctly leaves it untouched rather than converting
//      it - the incompatibility is XST's, not sv2v's.
//
//      Semantics match $clog2 exactly, including its edge cases:
//      clog2(0) = 0, clog2(1) = 0, clog2(2) = 1, clog2(3) = 2, clog2(4) = 2.
//
//  Date:        2026-09-23
//---------------------------------------------------------------------------------------
package math_common_pkg;

    function automatic integer clog2;
        input integer value;
        integer i;
        integer temp;
        begin
            // Fixed-trip-count loop with a +1 step only (not the more obvious
            // i = i >> 1 shift-based version): XST 14.7's for-loop synthesis
            // only accepts +/- as the step operator and requires a static
            // stop condition, confirmed while bringing up ml505_xc5vlx50t.
            temp = 1;
            clog2 = 0;
            for (i = 0; i < 32; i = i + 1) begin
                if (temp < value) begin
                    temp = temp * 2;
                    clog2 = clog2 + 1;
                end
            end
        end
    endfunction

endpackage : math_common_pkg
