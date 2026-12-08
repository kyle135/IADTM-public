`timescale 1ns / 1ps
//============================================================================
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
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

    localparam int NB = $clog2(N) > 0 ? $clog2(N) : 1;
    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [1:0] HTRANS_SEQ    = 2'b11;

    // Round-robin pick: first requester after `last`, wrapping; `last` if none.
    function automatic [NB-1:0] next_grant(
        input [N-1:0]   req,
        input [NB-1:0]  last
    );
        integer i;
        integer idx;
        reg     found;
    begin
        next_grant = last;
        found      = 1'b0;
        for (i = 1; i <= N; i = i + 1) begin
            idx = (last + i) % N;
            if (!found && req[idx]) begin
                next_grant = idx[NB-1:0];
                found      = 1'b1;
            end
        end
    end
    endfunction

    //------------------------------------------------------------------------
    // State
    //------------------------------------------------------------------------
    reg  [NB-1:0]   r_grant;                // Master owning the slave address phase
    reg             r_dp_valid;             // A transfer is in the slave data phase
    reg  [NB-1:0]   r_dp_owner;             // Master whose transfer that is
    reg             r_last_valid;           // Last issued transfer exists ...
    reg  [NB-1:0]   r_last_owner;           // ... and came from this master
    reg  [N-1:0]    r_acc;                  // Master has an accepted transfer outstanding
    reg  [N-1:0]    r_pend;                 // ... that has not been issued yet
    reg  [N-1:0]    r_pend_write;           // Pending transfer attributes
    reg  [N*3-1:0]  r_pend_size;
    reg  [N*4-1:0]  r_pend_prot;
    reg  [N*A-1:0]  r_pend_addr;

    wire [N-1:0]    w_live;                 // Master presents a transfer (NONSEQ/SEQ)
    wire [N-1:0]    w_hready;               // HREADY seen by each master
    wire            w_src_pend;             // Address phase comes from the pending register
    wire            w_bus_valid;            // Slave address phase carries a transfer
    wire            w_issue;                // That transfer is accepted by the slave now
    wire [NB-1:0]   g = r_grant;

    genvar gi;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_master
            assign w_live[gi]   = i_m_HSEL[gi] && i_m_HTRANS[gi*2+1];
            // Outstanding transfer: wait for its own data phase; otherwise ready.
            assign w_hready[gi] = !r_acc[gi] ? 1'b1
                                : (r_dp_valid && (r_dp_owner == gi[NB-1:0]) && !r_pend[gi]) ? i_s_HREADY
                                : 1'b0;
            assign o_m_HRDATA[gi*D +: D] = i_s_HRDATA;
        end
    endgenerate
    assign o_m_HREADY = w_hready;

    //------------------------------------------------------------------------
    // Slave address phase: the granted master's pending transfer, else its live one
    //------------------------------------------------------------------------
    assign w_src_pend  = r_pend[g];
    assign w_bus_valid = w_src_pend || w_live[g];
    assign w_issue     = w_bus_valid && i_s_HREADY;

    assign o_s_HSEL   = w_bus_valid;
    assign o_s_HWRITE = w_src_pend ? r_pend_write[g]       : i_m_HWRITE[g];
    assign o_s_HSIZE  = w_src_pend ? r_pend_size[g*3 +: 3] : i_m_HSIZE[g*3 +: 3];
    assign o_s_HPROT  = w_src_pend ? r_pend_prot[g*4 +: 4] : i_m_HPROT[g*4 +: 4];
    assign o_s_HADDR  = w_src_pend ? r_pend_addr[g*A +: A] : i_m_HADDR[g*A +: A];
    assign o_s_HTRANS = !w_bus_valid ? HTRANS_IDLE
                      : (w_src_pend || !(r_last_valid && r_last_owner == g)) ? HTRANS_NONSEQ
                      : i_m_HTRANS[g*2 +: 2];

    // Write data belongs to the data phase, so it follows the data-phase owner.
    assign o_s_HWDATA = i_m_HWDATA[r_dp_owner*D +: D];

    //------------------------------------------------------------------------
    // Arbitration request: pending or live, not counting the master whose
    // transfer is issued this cycle, so others get a turn; a master alone on
    // the bus keeps the grant (next_grant returns `last` when nobody else asks).
    //------------------------------------------------------------------------
    wire [N-1:0] w_issued = w_issue ? (N'(1) << g) : '0;
    wire [N-1:0] w_req    = (r_pend | w_live) & ~w_issued;

    integer k;
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_grant      <= '0;
            r_dp_valid   <= 1'b0;
            r_dp_owner   <= '0;
            r_last_valid <= 1'b0;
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
                    r_dp_owner   <= g;
                    r_last_valid <= 1'b1;
                    r_last_owner <= g;
                end
            end

            // Per-master input stage
            for (k = 0; k < N; k = k + 1) begin
                if (w_issue && w_src_pend && (g == k[NB-1:0])) begin
                    r_pend[k] <= 1'b0;                      // pending transfer issued
                end
                if (w_hready[k]) begin
                    // Any outstanding transfer completes; a live one is accepted.
                    r_acc[k] <= w_live[k];
                    if (w_live[k] && !(w_issue && !w_src_pend && (g == k[NB-1:0]))) begin
                        r_pend[k]             <= 1'b1;      // accepted but not on the slave
                        r_pend_write[k]       <= i_m_HWRITE[k];
                        r_pend_size[k*3 +: 3] <= i_m_HSIZE[k*3 +: 3];
                        r_pend_prot[k*4 +: 4] <= i_m_HPROT[k*4 +: 4];
                        r_pend_addr[k*A +: A] <= i_m_HADDR[k*A +: A];
                    end
                end
            end

            // Grant: re-arbitrate when the address phase completes or is idle.
            if (w_issue || !w_bus_valid) begin
                if (|w_req) r_grant <= next_grant(w_req, g);
            end
        end
    end

endmodule : ahb_arbiter

`default_nettype wire
