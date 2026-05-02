`timescale 1ns / 1ps
//============================================================================
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ahb_arbiter
// Description:  Parameterized N-master AHB-Lite round-robin arbiter.
//               Accepts N AHB-Lite master ports and multiplexes them onto
//               a single AHB-Lite slave port. Uses round-robin priority
//               to ensure fairness. Supports back-to-back transfers when
//               the slave is ready.
//
// Parameters:
//   N  — Number of masters (default 4)
//   A  — Address width     (default 32)
//   D  — Data width        (default 32)
//
// Protocol: AHB-Lite (no split/retry, single-layer).
//           Each master sees HREADY deasserted when another master is
//           granted or the slave is busy.
//
// Arbitration: Strict round-robin starting from the master after the last
//              granted master. All N masters are served in turn.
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
    input  wire [N*2-1:0]   m_HTRANS,       // 2 bits per master, packed [master*2 +: 2]
    input  wire [N*3-1:0]   m_HSIZE,        // 3 bits per master
    input  wire [N*4-1:0]   m_HPROT,        // 4 bits per master
    input  wire [N*A-1:0]   m_HADDR,        // A bits per master
    input  wire [N*D-1:0]   m_HWDATA,       // D bits per master
    output wire [N*D-1:0]   m_HRDATA,       // Broadcast slave read data to all masters
    output wire [N-1:0]     m_HREADY,       // Per-master ready (only granted master sees slave HREADY)

    // ---- Slave port (single downstream AHB-Lite slave) ----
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

    reg  [NB-1:0] grant_r;          // Index of currently-granted master
    reg  [NB-1:0] last_grant_r;     // Last granted master (round-robin start point)
    reg            active_r;         // A transfer is in-progress (data phase pending)

    // Request vector: master asserts HSEL and HTRANS is non-IDLE
    wire [N-1:0] request;
    genvar gi;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_req
            assign request[gi] = m_HSEL[gi] && (m_HTRANS[gi*2 +: 2] != 2'b00);
        end
    endgenerate

    // Round-robin next-grant function: starting from (last+1) mod N,
    // return the index of the first master with a pending request.
    // Returns `last` when no request is pending (caller checks |request).
    function automatic [NB-1:0] next_grant(
        input [N-1:0]   req,
        input [NB-1:0]  last
    );
        integer i;
        integer tmp;
        reg [NB-1:0] candidate;
        reg found;
    begin
        next_grant = last;
        found = 1'b0;
        for (i = 0; i < N; i = i + 1) begin
            if (!found) begin
                tmp = (last + 1 + i) % N;
                candidate = tmp[NB-1:0];
            end
            if (!found && req[candidate]) begin
                next_grant = candidate;
                found = 1'b1;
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
            // Slave acknowledged current transfer, or bus is idle → re-arbitrate
            if (|request) begin
                grant_r      <= next_grant(request, active_r ? grant_r : last_grant_r);
                last_grant_r <= active_r ? grant_r : last_grant_r;
                active_r     <= 1'b1;
            end
            else begin
                // No requests → bus idles; preserve last grant for round-robin continuity
                if (active_r) last_grant_r <= grant_r;
                active_r <= 1'b0;
            end
        end
    end

    // ================================================================
    // Address-phase mux: route granted master signals to slave
    // ================================================================
    wire [NB-1:0] g = grant_r;

    assign s_HSEL   = active_r && request[g];
    assign s_HWRITE = m_HWRITE[g];
    assign s_HTRANS = m_HTRANS[g*2 +: 2];
    assign s_HSIZE  = m_HSIZE [g*3 +: 3];
    assign s_HPROT  = m_HPROT [g*4 +: 4];
    assign s_HADDR  = m_HADDR [g*A +: A];

    // ================================================================
    // Data-phase mux: write data from granted master
    // ================================================================
    // Grant is held until HREADY, so the same master owns both phases.
    assign s_HWDATA = m_HWDATA[g*D +: D];

    // ================================================================
    // Read data broadcast + per-master HREADY
    // ================================================================
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_resp
            // Broadcast: all masters receive the same slave read data
            assign m_HRDATA[gi*D +: D] = s_HRDATA;

            // HREADY:
            //   - Granted active master → sees the real slave HREADY
            //   - Non-requesting master  → HREADY=1 (do not stall its pipeline)
            //   - Requesting but not granted → HREADY=0 (stalled, waiting)
            assign m_HREADY[gi] = (active_r && (gi[NB-1:0] == g)) ? s_HREADY :
                                  (!request[gi])                   ? 1'b1     : 1'b0;
        end
    endgenerate

endmodule : ahb_arbiter
