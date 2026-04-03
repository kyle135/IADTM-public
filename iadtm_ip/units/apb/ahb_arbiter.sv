`timescale 1ns / 1ps
//============================================================================
// Module:  ahb_arbiter
// Description: Parameterized N-master AHB-Lite round-robin arbiter.
//              Accepts N AHB-Lite master ports and multiplexes them onto
//              a single AHB-Lite slave port. Uses round-robin priority
//              to ensure fairness. Supports back-to-back transfers when
//              the slave is ready.
//
// Parameters:
//   N  — Number of masters (default 4)
//   A  — Address width (default 32)
//   D  — Data width (default 32)
//
// Protocol: AHB-Lite (no split/retry, single-layer).
//           Each master sees HREADY deasserted when another master is
//           granted or the slave is busy.
//============================================================================

module ahb_arbiter
#(
    parameter int N = 4,
    parameter int A = 32,
    parameter int D = 32
)(
    input  wire             clk,
    input  wire             rstn,

    // ---- Master ports (active-high HSEL acts as request) ----
    input  wire [N-1:0]     m_HSEL,
    input  wire [N-1:0]     m_HWRITE,
    input  wire [N*2-1:0]   m_HTRANS,       // 2 bits per master, packed
    input  wire [N*3-1:0]   m_HSIZE,        // 3 bits per master
    input  wire [N*4-1:0]   m_HPROT,        // 4 bits per master
    input  wire [N*A-1:0]   m_HADDR,        // A bits per master
    input  wire [N*D-1:0]   m_HWDATA,       // D bits per master
    output wire [N*D-1:0]   m_HRDATA,       // Broadcast slave read data
    output wire [N-1:0]     m_HREADY,       // Per-master ready

    // ---- Slave port (active output to downstream) ----
    output wire             s_HSEL,
    output wire             s_HWRITE,
    output wire [  1:0]     s_HTRANS,
    output wire [  2:0]     s_HSIZE,
    output wire [  3:0]     s_HPROT,
    output wire [A-1:0]     s_HADDR,
    output wire [D-1:0]     s_HWDATA,
    input  wire [D-1:0]     s_HRDATA,
    input  wire             s_HREADY
);

    // ================================================================
    // Grant logic
    // ================================================================
    localparam int NB = $clog2(N) > 0 ? $clog2(N) : 1;

    reg  [NB-1:0] grant_r;          // Current grant (index of active master)
    reg  [NB-1:0] last_grant_r;     // Last granted master (for round-robin)
    reg            active_r;         // A transfer is in progress (data phase)

    // Request vector: master asserts HSEL and HTRANS is non-IDLE
    wire [N-1:0] request;
    genvar gi;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_req
            assign request[gi] = m_HSEL[gi] && (m_HTRANS[gi*2 +: 2] != 2'b00);
        end
    endgenerate

    // Round-robin next grant: starting from last_grant+1, find first requester
    function automatic [NB-1:0] next_grant(
        input [N-1:0]   req,
        input [NB-1:0]  last
    );
        integer i;
        reg [NB-1:0] candidate;
    begin
        next_grant = last;
        for (i = 0; i < N; i = i + 1) begin
            candidate = (last + 1 + i) % N;
            if (req[candidate]) begin
                next_grant = candidate;
                disable next_grant;  // SystemVerilog: break
            end
        end
    end
    endfunction

    // Grant state machine
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            grant_r      <= '0;
            last_grant_r <= '0;
            active_r     <= 1'b0;
        end
        else if (s_HREADY || !active_r) begin
            // Slave finished current transfer (or bus is idle)
            if (|request) begin
                grant_r      <= next_grant(request, active_r ? grant_r : last_grant_r);
                last_grant_r <= active_r ? grant_r : last_grant_r;
                active_r     <= 1'b1;
            end
            else begin
                active_r <= 1'b0;
            end
        end
    end

    // ================================================================
    // Address-phase mux (active master → slave)
    // ================================================================
    wire [NB-1:0] g = grant_r;

    assign s_HSEL   = active_r && request[g];
    assign s_HWRITE = m_HWRITE[g];
    assign s_HTRANS = m_HTRANS[g*2 +: 2];
    assign s_HSIZE  = m_HSIZE[g*3 +: 3];
    assign s_HPROT  = m_HPROT[g*4 +: 4];
    assign s_HADDR  = m_HADDR[g*A +: A];

    // ================================================================
    // Data-phase mux
    // ================================================================
    // Write data comes from the granted master (data phase is one cycle
    // behind the address phase in AHB-Lite, but since we hold the grant
    // until HREADY, the same master is still active).
    assign s_HWDATA = m_HWDATA[g*D +: D];

    // ================================================================
    // Read data broadcast + per-master HREADY
    // ================================================================
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_resp
            // All masters see the same read data
            assign m_HRDATA[gi*D +: D] = s_HRDATA;

            // HREADY: only the granted master sees the slave's HREADY.
            // All others are held off (HREADY=0) so they stall.
            // Exception: if a master has no active request, return HREADY=1
            // so it doesn't stall its own pipeline unnecessarily.
            assign m_HREADY[gi] = (active_r && (gi[NB-1:0] == g)) ? s_HREADY :
                                  (!request[gi]) ? 1'b1 : 1'b0;
        end
    endgenerate

endmodule
