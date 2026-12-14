//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        dvi_serializer.sv
// Module:      dvi_serializer
// Description: Parallel-to-serial 10:1 TMDS bit serializer. Real hardware
//              output, not a simulation stub: display/hdmi's existing
//              serializer just outputs bit 0 of the TMDS word directly every
//              pixel clock ("In simulation, drive parallel data directly as
//              pseudo-serial") and is explicitly not synthesizable for real
//              video.
//
//              TECHNOLOGY parameter selects the implementation:
//                "GENERIC" (default) - portable DDR-output-register plus
//                  shift-register serializer. Synthesizable on any FPGA
//                  family (no vendor primitives), verified by roundtrip
//                  simulation (see hvl/). This is the one to trust today.
//                "VIRTEX5" - Xilinx OSERDES2 in MASTER/SLAVE cascade
//                  (DATA_WIDTH=5, DATA_RATE_OQ=DDR -> 5*2=10:1), the
//                  standard Xilinx pattern for Virtex-4/5 TMDS output.
//                  UNVERIFIED: written directly from the OSERDES2
//                  functional model's documented behavior
//                  ($XILINX/verilog/src/unisims/OSERDES2.v), not cross-
//                  checked against a Xilinx application note or reference
//                  design (none was available locally) or real hardware.
//                  The 5th data bit's cascade routing (SHIFTIN/SHIFTOUT
//                  wiring between the two instances) is the part most
//                  likely to be wrong if this has a bug - simulate against
//                  the GENERIC path's known-good serial stream before
//                  trusting this on a board.
//
//                "SERIES7" - the GENERIC phase logic feeding Xilinx 7-series
//                  ODDR cells (SAME_EDGE), one for serial_out and one, fed
//                  the inverse, for serial_out_n, so both wires of a
//                  pseudo-differential pair leave from their own I/O
//                  register. Hardware Verified 2026-12-05 on the ZedBoard
//                  with the Sipeed PMOD DVI (peripheral/pmod/sipeed_dvi,
//                  dvi_zedboard), simulation-verified in hvl/dvi_tx_tb. Outside
//                  Vivado synthesis (no XILINX_VIVADO define) the ODDRs are
//                  modelled behaviourally, so it simulates anywhere.
//
//              Both paths take clk_5x (5x the pixel clock) and clk_pixel,
//              and output one serial bit per clk_5x edge (DDR: both edges
//              toggle, hence 5x clock -> 10 bits per pixel period).
//---------------------------------------------------------------------------------------
`default_nettype none
module dvi_serializer
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter TECHNOLOGY = "GENERIC"    // "GENERIC", "SERIES7" (verified) or "VIRTEX5" (unverified)
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire       clk_pixel,        // Pixel clock (parallel-side load rate)
    input  wire       clk_5x,           // 5x pixel clock (serial-side shift rate, DDR)
    input  wire       rst_n,            // Active-low reset, clk_5x domain
    //----------------------------------//-----------------------------------------------
    // Parallel input                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [9:0] tmds_word,        // 10-bit TMDS word, tmds_word[0] sent first
    //----------------------------------//-----------------------------------------------
    // Serial output                    // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        serial_out,      // Serial bit stream, one bit per clk_5x edge
    output wire        serial_out_n     // Its inverse (the N wire of a pseudo-differential pair)
);

    generate
        if (TECHNOLOGY == "GENERIC") begin : GEN_GENERIC
            //-----------------------------------------------------------------------
            // Generic DDR-emulated serializer, indexed rather than shifted.
            //   - r_hold captures the full 10-bit tmds_word once per pixel period
            //     (at phase 4 -> 0 rollover).
            //   - r_pair captures BOTH bits of the current phase's 2-bit group
            //     {odd,even} = tmds_word[2*phase+1 -: 2] together, at a single
            //     clk_5x posedge, using r_phase's value from BEFORE that same
            //     edge (nonblocking-assignment semantics) - this deliberately
            //     avoids driving the two DDR halves from two different clock
            //     edges against a register that has already shifted out from
            //     under the second one, which silently sends the wrong bit
            //     pairing (caught by simulation while developing this module).
            //   - serial_out then just level-muxes between the two already-
            //     captured bits of r_pair by clk_5x, needing no further clocked
            //     logic. This is a combinational, clock-level-selected mux, not
            //     a true dual-edge-triggered DDR flip-flop - correct
            //     functionally (verified in hvl/), but real hardware should
            //     prefer a vendor ODDR primitive for the tightest output skew;
            //     this GENERIC path targets portability and correctness first.
            //-----------------------------------------------------------------------
            reg [2:0]  r_phase;          // 0..4, one pixel period = 5 clk_5x cycles
            reg [9:0]  r_hold;           // Captured once per pixel period
            reg [1:0]  r_pair;           // {odd_bit, even_bit} for the current phase

            always @(posedge clk_5x or negedge rst_n) begin
                if (!rst_n) begin
                    r_phase <= 3'd0;
                    r_hold  <= 10'd0;
                    r_pair  <= 2'd0;
                end
                else begin
                    case (r_phase)
                        3'd0: r_pair <= r_hold[1:0];
                        3'd1: r_pair <= r_hold[3:2];
                        3'd2: r_pair <= r_hold[5:4];
                        3'd3: r_pair <= r_hold[7:6];
                        default: r_pair <= r_hold[9:8];
                    endcase
                    if (r_phase == 3'd4) begin
                        r_phase <= 3'd0;
                        r_hold  <= tmds_word; // reload for the next pixel period
                    end
                    else begin
                        r_phase <= r_phase + 3'd1;
                    end
                end
            end

            assign serial_out   = clk_5x ? r_pair[0] : r_pair[1];
            assign serial_out_n = ~serial_out;
        end
        else if (TECHNOLOGY == "SERIES7") begin : GEN_SERIES7
            //-----------------------------------------------------------------------
            // Same phase/pair logic as GENERIC; the pair goes to ODDR cells.
            // SAME_EDGE: D1 and D2 are taken on the rising edge, D1 is driven
            // while the clock is high and D2 while it is low, so tmds_word[0]
            // still leaves first (one clk_5x later than GENERIC).
            //-----------------------------------------------------------------------
            reg [2:0]  r_phase;
            reg [9:0]  r_hold;
            reg [1:0]  r_pair;

            always @(posedge clk_5x or negedge rst_n) begin
                if (!rst_n) begin
                    r_phase <= 3'd0;
                    r_hold  <= 10'd0;
                    r_pair  <= 2'd0;
                end
                else begin
                    case (r_phase)
                        3'd0: r_pair <= r_hold[1:0];
                        3'd1: r_pair <= r_hold[3:2];
                        3'd2: r_pair <= r_hold[5:4];
                        3'd3: r_pair <= r_hold[7:6];
                        default: r_pair <= r_hold[9:8];
                    endcase
                    if (r_phase == 3'd4) begin
                        r_phase <= 3'd0;
                        r_hold  <= tmds_word;
                    end
                    else begin
                        r_phase <= r_phase + 3'd1;
                    end
                end
            end

`ifdef XILINX_VIVADO
            ODDR #( .DDR_CLK_EDGE ( "SAME_EDGE" ), .INIT ( 1'b0 ), .SRTYPE ( "SYNC" ) ) u_oddr_p (
                .Q ( serial_out ), .C ( clk_5x ), .CE ( 1'b1 ),
                .D1 ( r_pair[0] ), .D2 ( r_pair[1] ), .R ( 1'b0 ), .S ( 1'b0 ));
            ODDR #( .DDR_CLK_EDGE ( "SAME_EDGE" ), .INIT ( 1'b1 ), .SRTYPE ( "SYNC" ) ) u_oddr_n (
                .Q ( serial_out_n ), .C ( clk_5x ), .CE ( 1'b1 ),
                .D1 ( ~r_pair[0] ), .D2 ( ~r_pair[1] ), .R ( 1'b0 ), .S ( 1'b0 ));
`else
            // Behavioural ODDR (SAME_EDGE): both bits registered on the rising
            // edge, the second held over to the falling edge.
            reg r_q1, r_q2, r_q2_neg;
            always @(posedge clk_5x) begin
                r_q1 <= r_pair[0];
                r_q2 <= r_pair[1];
            end
            always @(negedge clk_5x) r_q2_neg <= r_q2;
            assign serial_out   = clk_5x ? r_q1 : r_q2_neg;
            assign serial_out_n = ~serial_out;
`endif
        end
        else if (TECHNOLOGY == "VIRTEX5") begin : GEN_VIRTEX5
            //-----------------------------------------------------------------------
            // UNVERIFIED - see the module header. Standard Xilinx Virtex-5
            // MASTER/SLAVE OSERDES2 cascade for DATA_WIDTH=5, DDR mode.
            //-----------------------------------------------------------------------
            wire w_shiftout1_m, w_shiftout2_m, w_shiftout3_m, w_shiftout4_m;
            wire w_shiftout3_s, w_shiftout4_s;   // declared before the master uses them
            assign serial_out_n = ~serial_out; // dvi_tx uses OBUFDS on serial_out instead

            OSERDES2 #(
                .DATA_RATE_OQ ( "DDR"    ),
                .DATA_RATE_OT ( "BUF"    ),
                .DATA_WIDTH   ( 5        ),
                .OUTPUT_MODE  ( "SINGLE_ENDED" ),
                .SERDES_MODE  ( "MASTER" )
            ) u_oserdes_master (
                .OQ        ( serial_out ),
                .SHIFTOUT1 ( w_shiftout1_m ),
                .SHIFTOUT2 ( w_shiftout2_m ),
                .SHIFTOUT3 (),
                .SHIFTOUT4 (),
                .TQ        (),
                .CLK0      ( clk_5x ),
                .CLK1      ( clk_5x ),
                .CLKDIV    ( clk_pixel ),
                .D1        ( tmds_word[0] ),
                .D2        ( tmds_word[1] ),
                .D3        ( tmds_word[2] ),
                .D4        ( tmds_word[3] ),
                .IOCE      ( 1'b1 ),
                .OCE       ( 1'b1 ),
                .RST       ( ~rst_n ),
                .SHIFTIN1  ( w_shiftout3_s ),
                .SHIFTIN2  ( w_shiftout4_s ),
                .SHIFTIN3  ( 1'b0 ),
                .SHIFTIN4  ( 1'b0 ),
                .T1        ( 1'b0 ),
                .T2        ( 1'b0 ),
                .T3        ( 1'b0 ),
                .T4        ( 1'b0 ),
                .TCE       ( 1'b0 ),
                .TRAIN     ( 1'b0 )
            );


            OSERDES2 #(
                .DATA_RATE_OQ ( "DDR"    ),
                .DATA_RATE_OT ( "BUF"    ),
                .DATA_WIDTH   ( 5        ),
                .OUTPUT_MODE  ( "SINGLE_ENDED" ),
                .SERDES_MODE  ( "SLAVE"  )
            ) u_oserdes_slave (
                .OQ        (),
                .SHIFTOUT1 (),
                .SHIFTOUT2 (),
                .SHIFTOUT3 ( w_shiftout3_s ),
                .SHIFTOUT4 ( w_shiftout4_s ),
                .TQ        (),
                .CLK0      ( clk_5x ),
                .CLK1      ( clk_5x ),
                .CLKDIV    ( clk_pixel ),
                .D1        ( tmds_word[4] ),
                .D2        ( 1'b0 ),
                .D3        ( 1'b0 ),
                .D4        ( 1'b0 ),
                .IOCE      ( 1'b1 ),
                .OCE       ( 1'b1 ),
                .RST       ( ~rst_n ),
                .SHIFTIN1  ( w_shiftout1_m ),
                .SHIFTIN2  ( w_shiftout2_m ),
                .SHIFTIN3  ( 1'b0 ),
                .SHIFTIN4  ( 1'b0 ),
                .T1        ( 1'b0 ),
                .T2        ( 1'b0 ),
                .T3        ( 1'b0 ),
                .T4        ( 1'b0 ),
                .TCE       ( 1'b0 ),
                .TRAIN     ( 1'b0 )
            );
        end
    endgenerate

endmodule : dvi_serializer
`default_nettype wire
