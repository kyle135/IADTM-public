//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_mem.sv
//  Module:      ss_vdp1_mem
//  Description:
//      VDP1's memory port shared among its N clients (Saturn Gate 6 step 2,
//      doc/SS_GATE6.md); ss_v1_axi describes the port. Client 0 goes first, then 1, and so
//      on: the display, the CPU ("the system controller over drawing", VDP1 manual 2.1),
//      erase/write, drawing.
//
//      A client holds its command until o_gnt. Read data comes back in the order the reads
//      were taken, so a queue of owners sends each beat to its client; a client must take
//      every beat, and may have several reads on their way (4 in all).
//
//      The clients are reset by the SMPC while the DDR goes on (i_cli_rst_n), so a read may
//      come back after its client's reset: such reads are marked then, and their data dropped.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_mem
#(  parameter int N = 4,
    localparam int W = $clog2(N)
)
(   input  wire                 i_clk,          // Fabric clock
    input  wire                 i_rst_n,        // The memory's reset (power-on)
    input  wire                 i_cli_rst_n,    // The clients' reset
    // The clients
    input  wire  [N-1:0]        i_req,
    input  wire  [N-1:0]        i_we,
    input  wire  [N-1:0][19:3]  i_adr,
    input  wire  [N-1:0][3:0]   i_len,
    input  wire  [N-1:0][63:0]  i_wdat,
    input  wire  [N-1:0][7:0]   i_wstrb,
    output logic [N-1:0]        o_gnt,
    output logic [N-1:0]        o_rvalid,
    output logic                o_rlast,
    output logic [63:0]         o_rdat,
    // The memory port
    output logic                o_mem_req,
    output logic                o_mem_we,
    output logic [19:3]         o_mem_adr,
    output logic [3:0]          o_mem_len,
    output logic [63:0]         o_mem_wdat,
    output logic [7:0]          o_mem_wstrb,
    input  wire                 i_mem_gnt,
    input  wire                 i_mem_rvalid,
    input  wire                 i_mem_rlast,
    input  wire  [63:0]         i_mem_rdat
);
    logic [W-1:0] w_sel;
    always_comb begin
        w_sel = '0;
        for (int k = N - 1; k >= 0; k--) if (i_req[k]) w_sel = W'(k);
    end

    logic [3:0][W-1:0] r_own;                   // [0] the read whose data is next
    logic [3:0]        r_dead;
    logic [2:0]        r_n;

    wire w_full = r_n[2];
    assign o_mem_req   = |i_req && i_cli_rst_n && (i_we[w_sel] || !w_full);
    assign o_mem_we    = i_we[w_sel];
    assign o_mem_adr   = i_adr[w_sel];
    assign o_mem_len   = i_len[w_sel];
    assign o_mem_wdat  = i_wdat[w_sel];
    assign o_mem_wstrb = i_wstrb[w_sel];
    always_comb begin
        o_gnt    = '0;
        o_rvalid = '0;
        o_gnt[w_sel]       = o_mem_req && i_mem_gnt;
        o_rvalid[r_own[0]] = i_mem_rvalid && !r_dead[0];
    end
    assign o_rlast = i_mem_rlast;
    assign o_rdat  = i_mem_rdat;

    wire w_push = o_mem_req && i_mem_gnt && !o_mem_we;
    wire w_pop  = i_mem_rvalid && i_mem_rlast;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_own <= '0; r_dead <= '0; r_n <= '0;
        end else begin
            logic [3:0][W-1:0] v_own;
            logic [3:0]        v_dead;
            logic [2:0]        v_n;
            v_own  = r_own;
            v_dead = r_dead;
            v_n    = r_n;
            if (w_pop) begin
                v_own  = {W'(0), r_own[3:1]};
                v_dead = {1'b0, r_dead[3:1]};
                v_n    = v_n - 3'd1;
            end
            if (w_push) begin
                v_own[v_n[1:0]]  = w_sel;
                v_dead[v_n[1:0]] = 1'b0;
                v_n              = v_n + 3'd1;
            end
            r_own  <= v_own;
            r_dead <= i_cli_rst_n ? v_dead : 4'b1111;
            r_n    <= v_n;
        end
    end
endmodule
`default_nettype wire
