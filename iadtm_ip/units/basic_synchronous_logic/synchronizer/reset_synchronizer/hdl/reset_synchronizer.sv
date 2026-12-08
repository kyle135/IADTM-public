//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        reset_synchronizer.sv
//  Module:      reset_synchronizer
//  Description:
//      Per-domain reset synchroniser: asynchronous assertion, synchronous release.
//      o_rst_n falls as soon as i_async_rst_n falls, with or without a running clock,
//      and rises STAGES rising edges of i_clk after i_async_rst_n rises. Every flop
//      downstream uses o_rst_n as its synchronous i_rst_n (CODING_STANDARDS.md
//      section 11); while o_rst_n is low the domain sees at least STAGES - 1 clock
//      edges with reset asserted, so its synchronous-reset flops are cleared.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module reset_synchronizer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          STAGES = 3           // Release stages, at least 2
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Destination-domain clock
    input  wire            i_async_rst_n,       // Reset request, active low, asynchronous
    output logic           o_rst_n              // Domain reset, active low, released on i_clk
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // ASYNC_REG on the whole chain: Vivado keeps the stages together and does not
    // replicate or retime them; Quartus preserves them.
    // The last stage is o_rst_n, which downstream logic samples synchronously.
    /* verilator lint_off SYNCASYNCNET */
    (* async_reg = "true" *)
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS; -name PRESERVE_REGISTER ON; -name DONT_MERGE_REGISTER ON" *)
    logic [STAGES-1:0]     r_sync;              // Release shift register
    /* verilator lint_on SYNCASYNCNET */

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_rst_n = r_sync[STAGES-1];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // async reset: reset synchroniser (CODING_STANDARDS.md section 11). It generates the
    // domain's synchronous reset, so it must assert without a clock edge.
    always_ff @(posedge i_clk, negedge i_async_rst_n) begin : RST_SYNC
        if (!i_async_rst_n) r_sync <= '0;
        else                r_sync <= {r_sync[STAGES-2:0], 1'b1};
    end : RST_SYNC

    //-----------------------------------------------------------------------------------
    // Elaboration checks
    //-----------------------------------------------------------------------------------
    if (STAGES < 2) begin : gen_bad_stages
        $error("reset_synchronizer: STAGES must be at least 2");
    end : gen_bad_stages

endmodule : reset_synchronizer
`default_nettype wire
