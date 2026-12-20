//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_v1mem_model.sv
//  Module:      ss_v1mem_model
//  Description:
//      For simulation only: VDP1's 1 MB of VRAM and framebuffers on its memory port
//      (hdl/ss_v1_axi.sv describes it), without an AXI bus between. mem[] is by byte address.
//      One command at a time, each LAT to LAT + JITTER clocks; n_cmds counts them.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_v1mem_model
#(  parameter int LAT    = 4,
    parameter int JITTER = 0
)
(   input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire           i_req,
    input  wire           i_we,
    input  wire  [19:3]   i_adr,
    input  wire  [3:0]    i_len,
    input  wire  [63:0]   i_wdat,
    input  wire  [7:0]    i_wstrb,
    output logic          o_gnt,
    output logic          o_rvalid,
    output logic          o_rlast,
    output logic [63:0]   o_rdat
);
    logic [7:0] mem [1048576];
    int         n_cmds = 0;
    logic       r_busy = 1'b0, r_we;
    logic [16:0] r_adr;
    logic [3:0]  r_left;
    int          r_cnt = 0;

    initial for (int k = 0; k < 1048576; k++) mem[k] = '0;
    assign o_gnt = i_req && !r_busy;

    always @(posedge i_clk) begin
        o_rvalid <= 1'b0;
        o_rlast  <= 1'b0;
        if (!i_rst_n) r_busy <= 1'b0;
        else if (o_gnt) begin
            n_cmds++;
            r_busy <= 1'b1;
            r_we   <= i_we;
            r_adr  <= i_adr;
            r_left <= i_len;
            r_cnt  <= LAT + ((JITTER > 0) ? int'($urandom_range(0, JITTER)) : 0);
            if (i_we)
                for (int n = 0; n <= int'(i_len); n++)
                    for (int b = 0; b < 8; b++)
                        if (i_wstrb[7-b]) mem[{i_adr + 17'(n), 3'(b)}] = i_wdat[8*(7-b) +: 8];
        end else if (r_busy) begin
            if (r_cnt > 0) r_cnt <= r_cnt - 1;
            else if (r_we) r_busy <= 1'b0;
            else begin
                for (int b = 0; b < 8; b++) o_rdat[8*(7-b) +: 8] <= mem[{r_adr, 3'(b)}];
                o_rvalid <= 1'b1;
                o_rlast  <= (r_left == 4'd0);
                r_adr    <= r_adr + 17'd1;
                r_left   <= r_left - 4'd1;
                if (r_left == 4'd0) r_busy <= 1'b0;
            end
        end
    end
endmodule
`default_nettype wire
