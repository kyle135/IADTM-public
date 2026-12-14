//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        zedboard_ddr_writer.sv
//  Module:      zedboard_ddr_writer
//  Description:
//      Writes zedboard_sd_loader's byte stream into the Zynq PS DDR over the AXI3 write
//      channels of an HP port (64 bits), as 16-beat INCR bursts of 128 bytes.
//
//      The bytes must come in order, each 128-byte chunk whole and aligned (the loader
//      writes whole 512-byte blocks to addresses that are multiples of 512). A chunk is
//      gathered in one half of a two-chunk buffer and written while the next fills the
//      other half; a chunk complete while the last is still unanswered sets o_err.
//      o_busy is high while a burst is outstanding: wait for it to fall (with the
//      loader done) before reading what was written.
//      Errors (o_err, sticky until reset): a response other than OKAY, an overrun, or
//      no handshake for TIMEOUT clocks (ps7_init not run).
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_ddr_writer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int TIMEOUT = 1 << 20             // Clocks without a handshake: an error
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] The AXI clock
    input  wire           i_rst_n,
    input  wire           i_we,                 // A byte
    input  wire  [31:0]   i_wadr,
    input  wire  [7:0]    i_wdat,
    output logic          o_busy,               // A burst outstanding
    output logic          o_err,
    output logic [31:0]   o_awaddr,
    output logic [3:0]    o_awlen,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic          o_wlast,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);

    localparam int TO_W = $clog2(TIMEOUT + 1);

    logic [63:0]          r_buf [0:31];         // {chunk half, beat}
    logic [63:0]          r_acc;                // The beat being gathered
    logic                 r_half;               // Half being filled
    logic                 r_whalf;              // Half being written
    logic [3:0]           r_beat;               // Beat being sent
    logic                 r_aw_pend, r_w_act, r_b_pend;
    logic [TO_W-1:0]      r_to;

    assign o_awlen  = 4'd15;
    assign o_awvalid = r_aw_pend;
    assign o_wvalid  = r_w_act;
    assign o_wdata   = r_buf[{r_whalf, r_beat}];
    assign o_wlast   = (r_beat == 4'd15);
    assign o_bready  = r_b_pend;
    assign o_busy    = r_aw_pend || r_w_act || r_b_pend;

    always_ff @(posedge i_clk) begin : WRITER
        if (!i_rst_n) begin
            r_half <= 1'b0; r_aw_pend <= 1'b0; r_w_act <= 1'b0; r_b_pend <= 1'b0;
            r_to <= '0; o_err <= 1'b0;
        end
        else begin
            if (i_we) begin
                r_acc[8*i_wadr[2:0] +: 8] <= i_wdat;
                if (i_wadr[2:0] == 3'd7) begin
                    r_buf[{r_half, i_wadr[6:3]}] <= {i_wdat, r_acc[55:0]};
                    if (i_wadr[6:3] == 4'd15) begin            // A whole chunk
                        if (o_busy) o_err <= 1'b1;
                        o_awaddr  <= {i_wadr[31:7], 7'd0};
                        r_whalf   <= r_half;
                        r_half    <= !r_half;
                        r_aw_pend <= 1'b1;
                        r_w_act   <= 1'b1;
                        r_b_pend  <= 1'b1;
                        r_beat    <= '0;
                        r_to      <= '0;
                    end
                end
            end
            if (r_aw_pend && i_awready) r_aw_pend <= 1'b0;
            if (r_w_act && i_wready) begin
                r_beat <= r_beat + 4'd1;
                if (o_wlast) r_w_act <= 1'b0;
            end
            if (r_b_pend && !r_aw_pend && !r_w_act && i_bvalid) begin
                r_b_pend <= 1'b0;
                if (i_bresp != 2'b00) o_err <= 1'b1;
            end
            if (o_busy) begin
                r_to <= r_to + 1'b1;
                if (r_to == TO_W'(TIMEOUT)) begin
                    o_err <= 1'b1; r_aw_pend <= 1'b0; r_w_act <= 1'b0; r_b_pend <= 1'b0;
                end
            end
        end
    end : WRITER

endmodule : zedboard_ddr_writer
`default_nettype wire
