//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sat_res.svh
//  Description:
//      Signed resize with optional saturation, as functions for inline use:
//
//          sat_resize(x)           x resized from W_INT to W_OUT signed bits
//          sat_resize_overflow(x)  1 when x does not fit in W_OUT signed bits
//
//      Include this file inside a module (or interface) that declares the parameters
//      the functions read:
//
//          parameter int W_INT    -- input width
//          parameter int W_OUT    -- output width
//          parameter bit SATURATE -- 1: clamp on overflow, 0: keep the low W_OUT bits
//
//      There is no include guard: each module that uses the functions includes the
//      file in its own scope. The sat_res module (hdl/sat_res.sv) wraps them.
//---------------------------------------------------------------------------------------

function automatic logic signed [W_OUT-1:0] sat_resize (
    input logic signed [W_INT-1:0] x
);
    /*
        Signed resize with optional saturation.

        Purpose
        -------
        Resize a signed fixed-point/intermediate value from W_INT bits to
        W_OUT bits.

        When SATURATE == 0:
            Return the normal resized value:
                - narrow: keep the low W_OUT bits
                - widen : sign-extend
                - equal : pass through

        When SATURATE == 1:
            If narrowing and the value does not fit in W_OUT signed bits,
            clamp to the signed W_OUT range:

                +overflow ->  0 followed by all 1s  = +MAX
                -overflow ->  1 followed by all 0s  = -MIN

        Why this avoids the prior synthesis issue
        -----------------------------------------
        Do NOT rewrite this as:

            if (x > POS_MAX) ...
            if (x < NEG_MIN) ...

        The previous signed-compare implementation was vulnerable to synthesis
        signedness ambiguity. In particular, Synplify synthesized cast
        localparams as unsigned in the comparison path, which caused negative
        values to be interpreted as large unsigned values and incorrectly rail
        to +full-scale.

        This implementation does not use any data-dependent signed relational
        comparisons. Instead, it checks the sign-extension pattern directly.

        Guard-bit rule
        --------------
        A signed W_INT-bit value fits in W_OUT signed bits iff all bits from
        the original sign bit down through the output sign bit are identical.

        In other words, this field must be either all 0s or all 1s:

            x[W_INT-1 : W_OUT-1]

        SystemVerilog indexed part-select form:

            x[W_INT-1 -: (W_INT-W_OUT+1)]

        Example: W_INT = 18, W_OUT = 16

            x[17:15] == 3'b000  -> positive in range
            x[17:15] == 3'b111  -> negative in range
            anything else       -> overflow

        This is exactly the sign-extension consistency check.
    */

    // If W_INT > W_OUT, GUARD_W is the width of:
    //
    //     x[W_INT-1 : W_OUT-1]
    //
    // If W_INT <= W_OUT, no saturation is needed, but keep GUARD_W legal.
    localparam int GUARD_W = (W_INT > W_OUT) ? (W_INT - W_OUT + 1) : 1;

    logic signed [W_OUT-1:0] y;
    logic [GUARD_W-1:0]      guard_bits;

    logic signed [W_OUT-1:0] pos_sat;
    logic signed [W_OUT-1:0] neg_sat;

    int i;

begin
    /*
        Build the raw resized value.

        Because both x and y are declared signed, this assignment performs the
        standard signed resize:

            W_INT > W_OUT : truncates MSBs, preserving low W_OUT bits
            W_INT < W_OUT : sign-extends
            W_INT = W_OUT : direct copy

        This avoids the explicit size-cast form W_OUT'(x).
    */
    /* verilator lint_off WIDTHTRUNC */
    /* verilator lint_off WIDTHEXPAND */
    y = x;
    /* verilator lint_on WIDTHEXPAND */
    /* verilator lint_on WIDTHTRUNC */

    /*
        Build saturation constants as bit patterns.

        pos_sat = 0 followed by all 1s
        neg_sat = 1 followed by all 0s

        Written procedurally instead of with replication so this remains robust
        even for small W_OUT values.
    */
    pos_sat = '0;
    neg_sat = '0;

    for (i = 0; i < W_OUT-1; i++) begin
        pos_sat[i] = 1'b1;
    end

    neg_sat[W_OUT-1] = 1'b1;

    /*
        Simulation-only debug aid.

        X/Z values in the input can make the guard-bit decision ambiguous.
        This check helps catch upstream reset/state/validity problems during
        simulation without affecting synthesis. It ignores time 0: a continuous
        assignment may call the function before its driver's declaration
        initializer has run, which is X for a moment in a 4-state simulator, not a
        design fault (Questa, VER-061).
    */
    // synthesis translate_off
    if ($isunknown(x) && ($time != 0)) begin
        $error("sat_resize received X/Z input: x=%b", x);
    end
    // synthesis translate_on

    /*
        The result is the raw resized value unless a saturating narrow
        overflows. (The function assigns its result instead of returning
        early: Yosys 0.30 does not accept return statements.)

        Non-saturating mode: the raw resized value.

        If the output is the same width or wider than the input, every signed
        input value is representable. Saturation is therefore unnecessary.
    */
    sat_resize = y;

    if (SATURATE && (W_INT > W_OUT)) begin
        /*
            Narrowing case.

            Extract the original sign bit down through the output sign bit.

            For W_INT > W_OUT:

                guard_bits = x[W_INT-1 : W_OUT-1]

            The value fits iff guard_bits is all 0s or all 1s.

            Reduction implementation:

                ~|guard_bits  -> true when all bits are 0
                 &guard_bits  -> true when all bits are 1

            This avoids both signed relational compares and equality compares
            against sized/signed constants.
        */
        guard_bits = x[W_INT-1 -: GUARD_W];

        if (!((~|guard_bits) || (&guard_bits))) begin
            /*
                Overflow direction is determined only from the original sign bit.

                sign = 0 -> positive overflow -> clamp to +MAX
                sign = 1 -> negative overflow -> clamp to -MIN
            */
            if (!x[W_INT-1]) begin
                sat_resize = pos_sat;
            end else begin
                sat_resize = neg_sat;
            end
        end
    end
end
endfunction

// 1 when x does not fit in W_OUT signed bits (only possible when narrowing), whatever
// SATURATE is: the value sat_resize returned was clamped (SATURATE = 1) or wrapped
// (SATURATE = 0). Same guard-bit rule as sat_resize.
/* verilator lint_off UNUSEDSIGNAL */
function automatic logic sat_resize_overflow (
    input logic signed [W_INT-1:0] x                // only the guard bits are read
);
/* verilator lint_on UNUSEDSIGNAL */
    localparam int GUARD_W = (W_INT > W_OUT) ? (W_INT - W_OUT + 1) : 1;

    logic [GUARD_W-1:0] guard_bits;

begin
    sat_resize_overflow = 1'b0;

    if (W_INT > W_OUT) begin
        guard_bits          = x[W_INT-1 -: GUARD_W];
        sat_resize_overflow = !((~|guard_bits) || (&guard_bits));
    end
end
endfunction
