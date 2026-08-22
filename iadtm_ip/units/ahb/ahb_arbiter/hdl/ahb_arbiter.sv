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

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int NB = $clog2(N) > 0 ? $clog2(N) : 1;

    //-----------------------------------------------------------------------------------
    // Tasks and Options
    //-----------------------------------------------------------------------------------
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

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    reg  [NB-1:0] grant_r;                  // Index of currently-granted master
    reg  [NB-1:0] last_grant_r;             // Last granted master (round-robin start point)
    reg           active_r;                 // A transfer is in-progress (data phase pending)

    // Request vector: master asserts HSEL and HTRANS is non-IDLE
    wire [N-1:0] request;
    // Grant vector: one-hot encoding of granted master
    wire [NB-1:0] g = grant_r;
    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    genvar gi;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_req
            assign request[gi] = i_m_HSEL[gi] && (i_m_HTRANS[gi*2 +: 2] != 2'b00);
        end
    endgenerate

    // Address-phase mux: route granted master signals to slave
    assign o_s_HSEL   = active_r && request[g];
    assign o_s_HWRITE = i_m_HWRITE[g];
    assign o_s_HTRANS = i_m_HTRANS[g*2 +: 2];
    assign o_s_HSIZE  = i_m_HSIZE [g*3 +: 3];
    assign o_s_HPROT  = i_m_HPROT [g*4 +: 4];
    assign o_s_HADDR  = i_m_HADDR [g*A +: A];
    // Data-phase mux: write data from granted master
    // Grant is held until HREADY, so the same master owns both phases.
    assign o_s_HWDATA = i_m_HWDATA[g*D +: D];

    // Read data broadcast + per-master HREADY
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_resp
            // Broadcast: all masters receive the same slave read data
            assign o_m_HRDATA[gi*D +: D] = i_s_HRDATA;

            // HREADY:
            //   - Granted active master → sees the real slave HREADY
            //   - Non-requesting master  → HREADY=1 (do not stall its pipeline)
            //   - Requesting but not granted → HREADY=0 (stalled, waiting)
            assign o_m_HREADY[gi] = (active_r && (gi[NB-1:0] == g)) ? i_s_HREADY :
                                     (!request[gi])                   ? 1'b1     : 1'b0;
        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    // Grant state machine
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            grant_r      <= '0;
            last_grant_r <= '0;
            active_r     <= 1'b0;
        end
        else if (i_s_HREADY || !active_r) begin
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



endmodule : ahb_arbiter
