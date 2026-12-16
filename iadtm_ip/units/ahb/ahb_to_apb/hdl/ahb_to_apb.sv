//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ahb_to_apb.sv
//  Module:      ahb_to_apb
//  Description:
//      AHB-Lite slave to APB4 master bridge (AMBA 3 AHB-Lite, AMBA APB protocol v2.0,
//      APB4). One AHB transfer becomes one APB transfer; the bridge holds the AHB data
//      phase (HREADYOUT low) until the APB slave answers.
//
//      An address phase is taken only when HSEL, HREADY (the bus's, from the decoder)
//      and HTRANS = NONSEQ or SEQ are all high, so the bridge can share a bus with other
//      slaves. IDLE and BUSY transfers get a zero-wait OKAY. A transfer runs: the first
//      data-phase cycle captures HWDATA; then the APB setup phase (PSEL, PADDR, PWRITE,
//      PWDATA, PSTRB, PPROT); then the access phase (PENABLE) until PREADY. The cycle
//      after PREADY completes the AHB data phase with HRDATA = PRDATA and OKAY, or, for
//      PSLVERR, starts the two-cycle ERROR response (HREADYOUT low then high, HRESP high
//      in both). A transfer takes at least four cycles.
//
//      PSTRB marks the bytes HSIZE and HADDR's low bits name for a write and is 0 for a
//      read, as APB4 requires. PPROT = {instruction = !HPROT[0], non-secure = 0,
//      privileged = HPROT[1]}. A and D are the same on both sides.
//
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module ahb_to_apb
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      A   = 32,            // Address width in bits
    parameter integer      D   = 32,            // Data width in bits: 8, 16, 32 or 64
    parameter integer      B   = D/8            // Byte lanes (derived)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // HCLK = PCLK
    input  wire           i_rst_n,              // HRESETn = PRESETn, active-low synchronous
    //------------------------------------------//---------------------------------------
    // AHB-Lite slave                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_hsel,               // Slave select (address phase)
    input  wire [  A-1:0] i_haddr,              // Address
    input  wire [    1:0] i_htrans,             // Transfer type
    input  wire           i_hwrite,             // Write
    input  wire [    2:0] i_hsize,              // Transfer size
    input  wire [    3:0] i_hprot,              // Protection
    input  wire [  D-1:0] i_hwdata,             // Write data (data phase)
    input  wire           i_hready,             // HREADY of the bus
    output logic          o_hreadyout,          // This slave's HREADYOUT
    output logic [ D-1:0] o_hrdata,             // Read data
    output logic          o_hresp,              // Response: 1 = ERROR
    //------------------------------------------//---------------------------------------
    // APB4 master                              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_psel,               // Select
    output logic          o_penable,            // Access phase
    output logic [ A-1:0] o_paddr,              // Address
    output logic          o_pwrite,             // Write
    output logic [ D-1:0] o_pwdata,             // Write data
    output logic [ B-1:0] o_pstrb,              // Write strobes (0 for a read)
    output logic [   2:0] o_pprot,              // Protection
    input  wire  [ D-1:0] i_prdata,             // Read data
    input  wire           i_pready,             // Ready
    input  wire           i_pslverr             // Error
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer LW = (B > 1) ? $clog2(B) : 1;    // Byte-lane index width

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {                  // Bridge state; what the cycle does
        S_IDLE   = 3'd0,                        // No transfer; HREADYOUT high
        S_DATA   = 3'd1,                        // First data-phase cycle: capture HWDATA
        S_SETUP  = 3'd2,                        // APB setup phase
        S_ACCESS = 3'd3,                        // APB access phase, until PREADY
        S_DONE   = 3'd4,                        // AHB data phase completes, OKAY
        S_ERR1   = 3'd5,                        // First ERROR cycle (HREADYOUT low)
        S_ERR2   = 3'd6                         // Second ERROR cycle (HREADYOUT high)
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    state_t       r_state;                      // Bridge state
    logic [A-1:0] r_adr;                        // Captured HADDR
    logic         r_wr;                         // Captured HWRITE
    logic [B-1:0] r_strb;                       // Byte lanes of the transfer
    logic [2:0]   r_prot;                       // PPROT of the transfer
    logic [D-1:0] r_wdata;                      // Captured HWDATA
    logic [D-1:0] r_rdata;                      // Captured PRDATA

    // Combinational signals
    logic         c_take;                       // An address phase is taken this cycle
    logic [B-1:0] c_strb;                       // Byte lanes HSIZE and HADDR name

    // Wire / connectivity signals
    wire          w_unused;                     // HTRANS[0] (SEQ = NONSEQ here) and
                                                // HPROT[3:2] (no PPROT for them)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    //   A new address phase can be taken whenever this slave's data phase ends with
    //   HREADYOUT high: idle, completing, or in the second ERROR cycle.
    assign w_unused = &{1'b0, i_htrans[0], i_hprot[3:2]};

    assign c_take = i_hsel && i_hready && i_htrans[1] &&
                    ((r_state == S_IDLE) || (r_state == S_DONE) || (r_state == S_ERR2));

    always_comb begin : BYTE_LANES
        logic [LW-1:0] c_lane;
        int            c_bytes;
        c_lane  = (B > 1) ? LW'(i_haddr) : '0;
        c_bytes = 1 << i_hsize;
        c_strb  = '0;
        for (int i = 0; i < B; i++)
            if ((i >= int'(c_lane)) && (i < int'(c_lane) + c_bytes))
                c_strb[i] = 1'b1;
    end : BYTE_LANES

    always_comb begin : OUTPUTS
        o_hreadyout = (r_state == S_IDLE) || (r_state == S_DONE) || (r_state == S_ERR2);
        o_hresp     = (r_state == S_ERR1) || (r_state == S_ERR2);
        o_hrdata    = r_rdata;
        o_psel      = (r_state == S_SETUP) || (r_state == S_ACCESS);
        o_penable   = (r_state == S_ACCESS);
        o_paddr     = r_adr;
        o_pwrite    = r_wr;
        o_pwdata    = r_wdata;
        o_pstrb     = r_wr ? r_strb : '0;
        o_pprot     = r_prot;
    end : OUTPUTS

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : BRIDGE
        if (!i_rst_n) begin
            r_state <= S_IDLE;
            r_adr   <= '0;
            r_wr    <= 1'b0;
            r_strb  <= '0;
            r_prot  <= '0;
            r_wdata <= '0;
            r_rdata <= '0;
        end
        else begin
            unique case (r_state)
                S_IDLE, S_DONE, S_ERR2: begin
                    if (c_take) begin
                        r_adr   <= i_haddr;
                        r_wr    <= i_hwrite;
                        r_strb  <= c_strb;
                        r_prot  <= {~i_hprot[0], 1'b0, i_hprot[1]};
                        r_state <= S_DATA;
                    end
                    else begin
                        r_state <= S_IDLE;
                    end
                end
                S_DATA: begin
                    r_wdata <= i_hwdata;
                    r_state <= S_SETUP;
                end
                S_SETUP: begin
                    r_state <= S_ACCESS;
                end
                S_ACCESS: begin
                    if (i_pready) begin
                        r_rdata <= i_prdata;
                        r_state <= i_pslverr ? S_ERR1 : S_DONE;
                    end
                end
                S_ERR1: begin
                    r_state <= S_ERR2;
                end
                default: begin
                    r_state <= S_IDLE;
                end
            endcase
        end
    end : BRIDGE

endmodule : ahb_to_apb
`default_nettype wire
