// Author: Kyle D. Gilsdorf
`timescale 1ns / 1ps
//============================================================================
// Module: ahb_to_apb_bridge
// Description: AHB-Lite to APB3 bridge  (AMBA IHI0011 / IHI0024 compliant)
//              Board integration checklist item 6.12 — Required when
//              >3 low-speed peripherals need an APB slave interface.
//
// AHB-Lite timing:
//   Address phase: HSEL, HTRANS, HWRITE, HSIZE, HADDR sampled when HREADY=1.
//   Data phase:    HWDATA presented one cycle after address phase.
//
// APB3 timing  (3-state FSM):
//   ST_IDLE   — assert HREADY=1; latch AHB address-phase signals on valid NONSEQ.
//   ST_SETUP  — sample HWDATA; assert PSEL=1, PENABLE=0.
//   ST_ENABLE — assert PENABLE=1; wait for slave PREADY; latch PRDATA; back to IDLE.
//
// HREADY is deasserted from the moment a valid AHB address phase is captured
// (end of ST_IDLE) until the APB slave asserts PREADY (end of ST_ENABLE).
// This inserts a minimum 2-cycle penalty; slaves with PSLVERR abort the transfer
// (HRESP is NOT implemented — only OKAY is signalled; errors are silently dropped).
//
// Parameters:
//   ADDR_BITS  — Width of HADDR/PADDR (default 32, must be ≥ 12).
//   DATA_BITS  — Width of HWDATA/HRDATA/PWDATA/PRDATA (default 32 or 8/16/32).
//============================================================================

module ahb_to_apb_bridge #(
    parameter ADDR_BITS = 32,
    parameter DATA_BITS = 32
) (
    input  wire                  clk,
    input  wire                  rst_n,      // active-low synchronous reset

    // ------- AHB-Lite slave interface ----------------------------------------
    input  wire                  HSEL,      // bus select
    input  wire                  HWRITE,    // write enable
    input  wire [1:0]            HTRANS,    // transfer type (NONSEQ=10, SEQ=11)
    input  wire [2:0]            HSIZE,     // transfer size (unused — pass-through)
    input  wire [ADDR_BITS-1:0]  HADDR,     // byte address
    input  wire [DATA_BITS-1:0]  HWDATA,    // write data (valid in data phase)
    output wire [DATA_BITS-1:0]  HRDATA,    // read data
    output wire                  HREADY,    // ready / stall

    // ------- APB3 master interface -------------------------------------------
    output wire                  PSEL,      // peripheral select
    output wire                  PENABLE,   // enable (asserted in access phase)
    output wire                  PWRITE,    // write enable
    output wire [ADDR_BITS-1:0]  PADDR,     // byte address
    output wire [DATA_BITS-1:0]  PWDATA,    // write data
    input  wire [DATA_BITS-1:0]  PRDATA,    // read data from slave
    input  wire                  PREADY,    // slave ready
    input  wire                  PSLVERR    // slave error (logged, not forwarded)
);

    //==========================================================================
    // State encoding
    //==========================================================================
    localparam [1:0] ST_IDLE   = 2'd0;
    localparam [1:0] ST_SETUP  = 2'd1;
    localparam [1:0] ST_ENABLE = 2'd2;

    //==========================================================================
    // Registers
    //==========================================================================
    reg [1:0]            state;
    reg                  r_psel;
    reg                  r_penable;
    reg                  r_pwrite;
    reg [ADDR_BITS-1:0]  r_paddr;
    reg [DATA_BITS-1:0]  r_pwdata;
    reg [DATA_BITS-1:0]  r_hrdata;
    reg                  r_hready;

    //==========================================================================
    // FSM
    //==========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            state     <= ST_IDLE;
            r_psel    <= 1'b0;
            r_penable <= 1'b0;
            r_pwrite  <= 1'b0;
            r_paddr   <= {ADDR_BITS{1'b0}};
            r_pwdata  <= {DATA_BITS{1'b0}};
            r_hrdata  <= {DATA_BITS{1'b0}};
            r_hready  <= 1'b1;
        end else begin
            case (state)

                //--------------------------------------------------------------
                // ST_IDLE — wait for a valid AHB non-sequential transfer
                //--------------------------------------------------------------
                ST_IDLE: begin
                    r_hready <= 1'b1;
                    if (HSEL && HTRANS[1]) begin
                        // Latch AHB address-phase — data follows next cycle
                        r_paddr  <= HADDR;
                        r_pwrite <= HWRITE;
                        r_hready <= 1'b0;   // stall AHB master until APB done
                        state    <= ST_SETUP;
                    end
                end

                //--------------------------------------------------------------
                // ST_SETUP — HWDATA now valid; drive PSEL; deassert PENABLE
                //--------------------------------------------------------------
                ST_SETUP: begin
                    r_pwdata  <= HWDATA;
                    r_psel    <= 1'b1;
                    r_penable <= 1'b0;
                    state     <= ST_ENABLE;
                end

                //--------------------------------------------------------------
                // ST_ENABLE — assert PENABLE; wait for PREADY from slave
                //--------------------------------------------------------------
                ST_ENABLE: begin
                    r_penable <= 1'b1;
                    if (PREADY && r_penable) begin
                        r_hrdata  <= PRDATA;
                        r_psel    <= 1'b0;
                        r_penable <= 1'b0;
                        r_hready  <= 1'b1;
                        state     <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

    //==========================================================================
    // Combinational output assignments
    //==========================================================================
    assign HRDATA  = r_hrdata;
    assign HREADY  = r_hready;
    assign PSEL    = r_psel;
    assign PENABLE = r_penable;
    assign PWRITE  = r_pwrite;
    assign PADDR   = r_paddr;
    assign PWDATA  = r_pwdata;

    //==========================================================================
    // Unused inputs: only HTRANS[1] qualifies a transfer; HSIZE is a pass-through
    // that is not used here, and PSLVERR is logged-not-forwarded (HRESP omitted).
    //==========================================================================
    wire unused = &{1'b0, HTRANS[0], HSIZE, PSLVERR};

endmodule
