`timescale 1ns / 1ps
//============================================================================
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// Module Name:  ahb_arbiter
// Description:  Parameterized N-master AHB-Lite round-robin arbiter, one slave
//               port. Each master port behaves like an AHB-Lite input stage:
//
//               - A master with no transfer outstanding sees HREADY = 1, so a
//                 transfer it presents is accepted at once. If it is not the
//                 one on the slave address bus that cycle (another master
//                 holds the grant, or the slave is stalling), the transfer is
//                 held in that master's pending register and issued later.
//               - A master with an accepted transfer sees HREADY = 0 until
//                 that transfer's data phase completes on the slave; then it
//                 sees the slave's HREADY. Its next address (pipelined) is
//                 accepted on the same edge, as in AHB-Lite.
//               - Data-phase ownership is tracked separately from the grant:
//                 HWDATA comes from the master whose transfer is in the slave
//                 data phase, not from the master granted the next address.
//
//               The grant moves round-robin at each completed address phase
//               (or when the address bus is idle); a master alone on the bus
//               keeps it and streams back to back. Replayed (pending)
//               transfers go out as NONSEQ, and a SEQ is passed through only
//               when the previous slave transfer came from the same master.
//               HRDATA is broadcast; only the data-phase owner sees HREADY.
//
// Parameters:
//   N  — Number of masters (default 4)
//   A  — Address width     (default 32)
//   D  — Data width        (default 32)
//
// Protocol: AHB-Lite (no split/retry, no HRESP, no HBURST/HMASTLOCK).
//============================================================================
`default_nettype none

module ahb_arbiter
#(  //--------------------------------------//-------------------------------------------
    // Parameter(s)                         // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int           N = 4,          // Number of masters
    parameter int           A = 32,         // Address width
    parameter int           D = 32          // Data width
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire             i_clk,          // Clock
    input  wire             i_rst_n,         // Asynchronous reset, active-low
    //--------------------------------------//-------------------------------------------
    // Master ports                         // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [N  -1:0] i_m_HSEL,         // Per-master select
    input  wire [N  -1:0] i_m_HWRITE,       // Per-master write (1=write, 0=read)
    input  wire [N*2-1:0] i_m_HTRANS,       // 2 bits per master, packed [master*2 +: 2]
    input  wire [N*3-1:0] i_m_HSIZE,        // 3 bits per master
    input  wire [N*4-1:0] i_m_HPROT,        // 4 bits per master
    input  wire [N*A-1:0] i_m_HADDR,        // A bits per master
    input  wire [N*D-1:0] i_m_HWDATA,       // D bits per master
    output wire [N*D-1:0] o_m_HRDATA,       // Broadcast slave read data to all masters
    output wire [N  -1:0] o_m_HREADY,       // Per-master ready (only granted master sees slave HREADY)
    //--------------------------------------//-------------------------------------------
    // Slave port                           // Descriptions    
    //--------------------------------------//-------------------------------------------
    output wire           o_s_HSEL,         // Slave select
    output wire           o_s_HWRITE,       // Slave write (1=write, 0=read)
    output wire [    1:0] o_s_HTRANS,       // Slave transfer type
    output wire [    2:0] o_s_HSIZE,        // Slave transfer size
    output wire [    3:0] o_s_HPROT,        // Slave protection
    output wire [A  -1:0] o_s_HADDR,        // Slave address
    output wire [D  -1:0] o_s_HWDATA,       // Slave write data
    input  wire [D  -1:0] i_s_HRDATA,       // Slave read data
    input  wire           i_s_HREADY        // Slave ready
);

    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [1:0] HTRANS_SEQ    = 2'b11;

    // Round-robin pick, one-hot in and out: master k wins if it asks and no master between the
    // last grant and k does.
    function automatic [N-1:0] next_grant(
        input [N-1:0]   req,
        input [N-1:0]   last
    );
        logic blocked;
    begin
        next_grant = '0;
        for (int l = 0; l < N; l++) begin
            blocked = !last[l];
            for (int i = 1; i <= N; i++) begin
                next_grant[(l + i) % N] |= req[(l + i) % N] && !blocked;
                blocked                 |= req[(l + i) % N];
            end
        end
    end
    endfunction

    //------------------------------------------------------------------------
    // State. Masters are one-hot, so that each one's choice between its pending and its live
    // transfer comes straight from r_pend and the masters combine in one AND-OR; an encoded grant
    // selecting first missed 10 ns at sky130's slow corner (HW-041).
    //------------------------------------------------------------------------
    reg  [N-1:0]    r_grant;                // Master owning the slave address phase, one-hot
    reg             r_dp_valid;             // A transfer is in the slave data phase
    reg  [N-1:0]    r_dp_owner;             // Master whose transfer that is, one-hot
    reg  [N-1:0]    r_last_owner;           // Master of the last issued transfer, 0 before the first
    reg  [N-1:0]    r_acc;                  // Master has an accepted transfer outstanding
    reg  [N-1:0]    r_pend;                 // ... that has not been issued yet
    reg  [N-1:0]    r_pend_write;           // Attributes of its last accepted transfer
    reg  [N*3-1:0]  r_pend_size;
    reg  [N*4-1:0]  r_pend_prot;
    reg  [N*A-1:0]  r_pend_addr;

    wire [N-1:0]    w_live;                 // Master presents a transfer (NONSEQ/SEQ)
    wire [N-1:0]    w_hready;               // HREADY seen by each master
    wire            w_bus_valid;            // Slave address phase carries a transfer
    wire            w_issue;                // That transfer is accepted by the slave now
    wire [N-1:0]    w_others;               // Masters asking, apart from the granted one

    genvar gi;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_master
            assign w_live[gi]   = i_m_HSEL[gi] && i_m_HTRANS[gi*2+1];
            // Outstanding transfer: wait for its own data phase; otherwise ready.
            assign w_hready[gi] = !r_acc[gi] ? 1'b1
                                : (r_dp_valid && r_dp_owner[gi] && !r_pend[gi]) ? i_s_HREADY
                                : 1'b0;
            assign o_m_HRDATA[gi*D +: D] = i_s_HRDATA;
        end
    endgenerate
    assign o_m_HREADY = w_hready;

    //------------------------------------------------------------------------
    // Slave address phase: the granted master's pending transfer, else its live one
    //------------------------------------------------------------------------
    assign w_bus_valid = |(r_grant & (r_pend | w_live));
    assign w_issue     = w_bus_valid && i_s_HREADY;

    logic           w_write;
    logic [    1:0] w_trans;
    logic [    2:0] w_size;
    logic [    3:0] w_prot;
    logic [A  -1:0] w_addr;
    logic [D  -1:0] w_wdata;

    always_comb begin : MASTER_MUX
        w_write = 1'b0;
        w_trans = HTRANS_IDLE;
        w_size  = '0;
        w_prot  = '0;
        w_addr  = '0;
        w_wdata = '0;
        for (int m = 0; m < N; m++) begin
            w_write |= r_grant[m] & (r_pend[m] ? r_pend_write[m] : i_m_HWRITE[m]);
            w_size  |= {3{r_grant[m]}} & (r_pend[m] ? r_pend_size[m*3 +: 3] : i_m_HSIZE[m*3 +: 3]);
            w_prot  |= {4{r_grant[m]}} & (r_pend[m] ? r_pend_prot[m*4 +: 4] : i_m_HPROT[m*4 +: 4]);
            w_addr  |= {A{r_grant[m]}} & (r_pend[m] ? r_pend_addr[m*A +: A] : i_m_HADDR[m*A +: A]);
            // A replayed transfer, or one after another master's, starts a new burst
            w_trans |= {2{r_grant[m]}} & (r_pend[m]       ? HTRANS_NONSEQ
                                        : !w_live[m]      ? HTRANS_IDLE
                                        : r_last_owner[m] ? i_m_HTRANS[m*2 +: 2]
                                        :                   HTRANS_NONSEQ);
            // Write data belongs to the data phase, so it follows the data-phase owner
            w_wdata |= {D{r_dp_owner[m]}} & i_m_HWDATA[m*D +: D];
        end
    end : MASTER_MUX

    assign o_s_HSEL   = w_bus_valid;
    assign o_s_HWRITE = w_write;
    assign o_s_HTRANS = w_trans;
    assign o_s_HSIZE  = w_size;
    assign o_s_HPROT  = w_prot;
    assign o_s_HADDR  = w_addr;
    assign o_s_HWDATA = w_wdata;

    //------------------------------------------------------------------------
    // Arbitration request: pending or live, not counting the granted master. The grant moves only
    // when that master's transfer is issued or it has none, so others get a turn; a master alone
    // on the bus keeps the grant.
    //------------------------------------------------------------------------
    assign w_others = (r_pend | w_live) & ~r_grant;

    integer k;
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_grant      <= N'(1);
            r_dp_valid   <= 1'b0;
            r_dp_owner   <= N'(1);
            r_last_owner <= '0;
            r_acc        <= '0;
            r_pend       <= '0;
            r_pend_write <= '0;
            r_pend_size  <= '0;
            r_pend_prot  <= '0;
            r_pend_addr  <= '0;
        end
        else begin
            // Slave data phase
            if (i_s_HREADY) begin
                r_dp_valid <= w_issue;
                if (w_issue) begin
                    r_dp_owner   <= r_grant;
                    r_last_owner <= r_grant;
                end
            end

            // Per-master input stage
            for (k = 0; k < N; k = k + 1) begin
                if (w_issue && r_pend[k] && r_grant[k]) begin
                    r_pend[k] <= 1'b0;                      // pending transfer issued
                end
                if (w_hready[k]) begin
                    // Any outstanding transfer completes; a live one is accepted.
                    r_acc[k] <= w_live[k];
                    if (w_live[k] && !(w_issue && !r_pend[k] && r_grant[k])) begin
                        r_pend[k] <= 1'b1;                  // accepted but not on the slave
                    end
                    // Copied whether it goes to pending or straight to the slave, which keeps the
                    // grant out of the enable; the copy is used only while r_pend is set.
                    if (w_live[k]) begin
                        r_pend_write[k]       <= i_m_HWRITE[k];
                        r_pend_size[k*3 +: 3] <= i_m_HSIZE[k*3 +: 3];
                        r_pend_prot[k*4 +: 4] <= i_m_HPROT[k*4 +: 4];
                        r_pend_addr[k*A +: A] <= i_m_HADDR[k*A +: A];
                    end
                end
            end

            // Grant: re-arbitrate when the address phase completes or is idle.
            if (w_issue || !w_bus_valid) begin
                if (|w_others) r_grant <= next_grant(w_others, r_grant);
            end
        end
    end

endmodule : ahb_arbiter

`default_nettype wire
