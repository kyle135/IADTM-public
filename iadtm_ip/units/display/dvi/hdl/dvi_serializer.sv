//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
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
//                "VIRTEX5" - Virtex-5 OSERDES pair, MASTER/SLAVE width
//                  expansion (DATA_WIDTH=10, DATA_RATE_OQ=DDR), UG190's 10:1
//                  pattern. Verified in simulation over the UNISIM model and as
//                  ISE's post-route SIMPRIM netlist with SDF timing
//                  (`make virtex5_check`, VER-016); not run on hardware.
//                  Until 2026-12-25 this branch used OSERDES2, the Spartan-6
//                  primitive, which never built for a Virtex-5.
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
    parameter TECHNOLOGY = "GENERIC"    // "GENERIC", "SERIES7" or "VIRTEX5"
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
            //   - serial_out is r_even while clk_5x is high and r_odd while it is low.
            //     Each of the two registers changes only in the half period in which
            //     the other one is selected: r_even on the falling edge, r_odd on the
            //     rising edge. So neither bit moves while it is on the wire. (Until
            //     2026-12-26 both changed on the rising edge, and the old even bit
            //     showed for a clock-to-output delay.)
            //   - Both take the group {odd,even} = r_hold[2*r_phase+1 -: 2], for the
            //     same r_phase: the falling edge comes half a period before the
            //     rising edge that steps it.
            //   - serial_out_n has registers and a mux of its own, not an inverter behind
            //     serial_out, so the two wires of the pair switch together.
            //   - This is a clock-selected mux, not a DDR flip-flop; real hardware
            //     should prefer a vendor ODDR primitive for the tightest skew.
            //-----------------------------------------------------------------------
            reg [2:0]  r_phase;          // 0..4, one pixel period = 5 clk_5x cycles
            reg [9:0]  r_hold;           // Captured once per pixel period
            reg        r_even;           // Bit sent while clk_5x is high
            reg        r_odd;            // Bit sent while clk_5x is low
            reg        r_even_n, r_odd_n; // Their inverses, for serial_out_n
            reg [1:0]  w_pair;           // {odd_bit, even_bit} of the current phase

            always_comb begin
                case (r_phase)
                    3'd0:    w_pair = r_hold[1:0];
                    3'd1:    w_pair = r_hold[3:2];
                    3'd2:    w_pair = r_hold[5:4];
                    3'd3:    w_pair = r_hold[7:6];
                    default: w_pair = r_hold[9:8];
                endcase
            end

            // No reset, which would make these slower: r_hold's reset clears them on the
            // first clock
            always_ff @(negedge clk_5x) {r_even, r_even_n} <= {w_pair[0], ~w_pair[0]};
            always_ff @(posedge clk_5x) {r_odd,  r_odd_n}  <= {w_pair[1], ~w_pair[1]};

            always_ff @(posedge clk_5x or negedge rst_n) begin
                if (!rst_n) begin
                    r_phase <= 3'd0;
                    r_hold  <= 10'd0;
                end
                else begin
                    if (r_phase == 3'd4) begin
                        r_phase <= 3'd0;
                        r_hold  <= tmds_word; // reload for the next pixel period
                    end
                    else begin
                        r_phase <= r_phase + 3'd1;
                    end
                end
            end

            assign serial_out   = clk_5x ? r_even   : r_odd;
            assign serial_out_n = clk_5x ? r_even_n : r_odd_n;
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
            // Virtex-5 OSERDES pair, 10:1 DDR (UG190, "OSERDES Width Expansion"):
            // DATA_WIDTH=10 with DATA_RATE_OQ=DDR needs a MASTER and a SLAVE. The
            // master takes word bits 0-5 on D1-D6, the slave bits 6-9 on D3-D6
            // (its D1/D2 are unused), and the slave's SHIFTOUT1/2 (its D3/D4
            // rank) feed the master's SHIFTIN1/2. D1 leaves first, so
            // tmds_word[0] is still the first bit on the wire. CLK is clk_5x
            // (both edges), CLKDIV is clk_pixel; the two must come from one
            // PLL/DCM, phase-aligned. The words are taken on CLKDIV's rising edge.
            //
            // SR is asserted with rst_n and released on a clk_pixel edge, as
            // UG190 asks (release synchronous to CLKDIV).
            //-----------------------------------------------------------------------
            reg  [1:0] r_sr_sync;
            wire       w_sr = r_sr_sync[1];
            wire       w_shift1, w_shift2;

            always @(posedge clk_pixel or negedge rst_n) begin
                if (!rst_n) r_sr_sync <= 2'b11;
                else        r_sr_sync <= {r_sr_sync[0], 1'b0};
            end

            assign serial_out_n = ~serial_out; // dvi_tx uses OBUFDS on serial_out instead

            OSERDES #(
                .DATA_RATE_OQ   ( "DDR"    ),
                .DATA_RATE_TQ   ( "BUF"    ),
                .DATA_WIDTH     ( 10       ),
                .INIT_OQ        ( 1'b0     ),
                .SERDES_MODE    ( "MASTER" ),
                .SRVAL_OQ       ( 1'b0     ),
                .TRISTATE_WIDTH ( 1        )
            ) u_oserdes_master (
                .OQ        ( serial_out   ),
                .SHIFTOUT1 (              ),
                .SHIFTOUT2 (              ),
                .TQ        (              ),
                .CLK       ( clk_5x       ),
                .CLKDIV    ( clk_pixel    ),
                .D1        ( tmds_word[0] ),
                .D2        ( tmds_word[1] ),
                .D3        ( tmds_word[2] ),
                .D4        ( tmds_word[3] ),
                .D5        ( tmds_word[4] ),
                .D6        ( tmds_word[5] ),
                .OCE       ( 1'b1         ),
                .REV       ( 1'b0         ),
                .SHIFTIN1  ( w_shift1     ),
                .SHIFTIN2  ( w_shift2     ),
                .SR        ( w_sr         ),
                .T1        ( 1'b0         ),
                .T2        ( 1'b0         ),
                .T3        ( 1'b0         ),
                .T4        ( 1'b0         ),
                .TCE       ( 1'b0         )
            );

            OSERDES #(
                .DATA_RATE_OQ   ( "DDR"    ),
                .DATA_RATE_TQ   ( "BUF"    ),
                .DATA_WIDTH     ( 10       ),
                .SERDES_MODE    ( "SLAVE"  ),
                .TRISTATE_WIDTH ( 1        )
            ) u_oserdes_slave (
                .OQ        (              ),
                .SHIFTOUT1 ( w_shift1     ),
                .SHIFTOUT2 ( w_shift2     ),
                .TQ        (              ),
                .CLK       ( clk_5x       ),
                .CLKDIV    ( clk_pixel    ),
                .D1        ( 1'b0         ),
                .D2        ( 1'b0         ),
                .D3        ( tmds_word[6] ),
                .D4        ( tmds_word[7] ),
                .D5        ( tmds_word[8] ),
                .D6        ( tmds_word[9] ),
                .OCE       ( 1'b1         ),
                .REV       ( 1'b0         ),
                .SHIFTIN1  ( 1'b0         ),
                .SHIFTIN2  ( 1'b0         ),
                .SR        ( w_sr         ),
                .T1        ( 1'b0         ),
                .T2        ( 1'b0         ),
                .T3        ( 1'b0         ),
                .T4        ( 1'b0         ),
                .TCE       ( 1'b0         )
            );
        end
    endgenerate

endmodule : dvi_serializer
`default_nettype wire
