//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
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
//              Both paths take clk_5x (5x the pixel clock) and clk_pixel,
//              and output one serial bit per clk_5x edge (DDR: both edges
//              toggle, hence 5x clock -> 10 bits per pixel period).
//---------------------------------------------------------------------------------------
`default_nettype none
module dvi_serializer
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter TECHNOLOGY = "GENERIC"    // "GENERIC" (verified) or "VIRTEX5" (unverified)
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
    output wire        serial_out       // Serial bit stream, one bit per clk_5x edge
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

            assign serial_out = clk_5x ? r_pair[0] : r_pair[1];
        end
        else if (TECHNOLOGY == "VIRTEX5") begin : GEN_VIRTEX5
            //-----------------------------------------------------------------------
            // UNVERIFIED - see the module header. Standard Xilinx Virtex-5
            // MASTER/SLAVE OSERDES2 cascade for DATA_WIDTH=5, DDR mode.
            //-----------------------------------------------------------------------
            wire w_shiftout1_m, w_shiftout2_m, w_shiftout3_m, w_shiftout4_m;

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

            wire w_shiftout3_s, w_shiftout4_s;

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
