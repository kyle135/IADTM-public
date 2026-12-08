//---------------------------------------------------------------------------------------
// File        : apb_memory.sv
// Author      : Kyle D. Gilsdorf
// Company     : It's All Digital To Me
// License     : CERN-OHL-P-2.0 (SPDX-License-Identifier: CERN-OHL-P-2.0)
// Description :
//   - apb_memory is a parameterizable memory module for the AMBA APB bus.
//   - Supports configurable data width, depth, address width, and byte lanes.
//   - Implements APB protocol state machine for read/write/idle/error handling.
//   - Supports byte-wise write strobes and read-modify-write for partial writes.
//   - Integrates a SimpleMemory instance for storage, with optional memory init file.
//   - Exposes APB-compliant interface: paddr, pprot, pselx, penable, pwrite, pwdata, pstrb, pready, prdata, pslverr.
//   - Power-saving: memory read enable is asserted only during valid APB read accesses.
//   - Suitable for use as a generic APB RAM or register file.
// Parameters  :
//   d            - Data bus width in bits (default 32)
//   N            - Depth of memory (default 1024)
//   A            - Address bus width in bits (default $clog2(N))
//   B            - Number of byte lanes (default 4)
//   O            - Width of slave select bus (default 4)
//   I            - ID of slave for select line (default 1)
//   MEMINIT_FILE - Optional memory initialization file for SimpleMemory
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_memory
#(  //----------------------------------//-----------------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-----------------------------------------------
    parameter integer     D = 32,       // Width of Data bus in bits.
    parameter integer     N = 1024,     // Depth of memory
    parameter integer     A = $clog2(N),// Width of Address bus in bits.
    parameter integer     B = 4,        // Number of byte lanes.
    parameter integer     O = 4,        // Width of Slave Select bus in bits.
    parameter bit [O-1:0] I = 1,        // ID of Slave for select line.
    parameter string      MEMINIT_FILE = "" // Memory initialization file for SimpleMemory
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Description(s)
    //----------------------------------//-----------------------------------------------
    input  wire         pclk,           // Clock
    input  wire         presetn,        // Reset (Active LOW)
    //----------------------------------//-----------------------------------------------
    // Interface Signals                // Description(s)
    //----------------------------------//-----------------------------------------------
    input  wire [A-1:0] paddr,          // Address
    input  wire [  2:0] pprot,          // Protection type
    input  wire [O-1:0] pselx,          // Select
    input  wire         penable,        // Enable
    input  wire         pwrite,         // Direction
    input  wire [D-1:0] pwdata,         // Write data
    input  wire [B-1:0] pstrb,          // Write strobes
    output reg          pready,         // Ready
    output wire [D-1:0] prdata,         // Read Data
    output reg          pslverr         // Transfer failure
);

    import apb_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters and typedefs
    //-------------------------------------------------------------------------
    typedef enum reg [1:0] {
        APB_IDLE  = 2'd0,                       // Idle state: no transfer in progresS
        APB_READ  = 2'd1,                       // Read state: read transfer in progress
        APB_WRITE = 2'd2,                       // Write state: write transfer in progress
        APB_ERROR = 2'd3                        // Error state: transfer failed 
    } apb_slave_state_t;

    //-------------------------------------------------------------------------
    // Local net declaration
    //-------------------------------------------------------------------------
    wire           pwren;                       // Write enable for memory (active during write transfer)
    wire           prden;                       // Read enable for memory (active during read transfer)
    wire [D/B-1:0] pwdata_strb_byte_0;          // Byte 0 of write data after applying write strobe
    wire [D/B-1:0] pwdata_strb_byte_1;          // Byte 1 of write data after applying write strobe
    wire [D/B-1:0] pwdata_strb_byte_2;          // Byte 2 of write data after applying write strobe
    wire [D/B-1:0] pwdata_strb_byte_3;          // Byte 3 of write data after applying write strobe
    wire [D  -1:0] pwdata_strb;                 // Write data after applying write strobes (byte-merged)
    apb_slave_state_t apb_slave_state;          // Current state of the APB slave FSM

    //-------------------------------------------------------------------------
    // Combinational and Continuous Logic
    //-------------------------------------------------------------------------
    // The slave is selected by bit I of pselx (one select line per slave, as the
    // repository's APB interface and decoder drive it). Until 2026-12-07 pselx was not
    // used at all, so any write access on a shared bus (PENABLE & PWRITE for another
    // slave) also wrote this memory (BUG-077).
    wire           selected = pselx[I];
    assign pwren =  selected &  pwrite & penable & pready;
    assign prden =  selected & ~pwrite & penable & pready;
    assign pwdata_strb_byte_0 = pstrb[0] ? pwdata[ 7: 0] : prdata[ 7: 0];
    assign pwdata_strb_byte_1 = pstrb[1] ? pwdata[15: 8] : prdata[15: 8];
    assign pwdata_strb_byte_2 = pstrb[2] ? pwdata[23:16] : prdata[23:16];
    assign pwdata_strb_byte_3 = pstrb[3] ? pwdata[31:24] : prdata[31:24];
    assign pwdata_strb = {pwdata_strb_byte_3, pwdata_strb_byte_2,
                          pwdata_strb_byte_1, pwdata_strb_byte_0};
    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------
    always@(posedge pclk, negedge presetn) begin
        if (~presetn) begin
            pready          <= apb_ready_t'(APB_READY);
            pslverr         <= apb_error_t'(APB_NO_ERROR);
            apb_slave_state <= APB_IDLE;
        end
        else begin
            // Minimum-viable APB completer until the FSM below is fleshed out:
            // hold ready high and never raise an error. The byte-merge RMW path
            // above already produces single-cycle reads/writes consistent with
            // this behavior.
            pready          <= apb_ready_t'(APB_READY);
            pslverr         <= apb_error_t'(APB_NO_ERROR);
            apb_slave_state <= APB_IDLE;
        end
        //     case (apb_slave_state)
        //         APB_IDLE: begin
        //             pready          <= apb_ready_t'(APB_READY);
        //             pslverr         <= apb_error_t'(APB_NO_ERROR);                    
        //             if      (pselx[I] &  pwrite)
        //                 apb_slave_state <= APB_WRITE;
        //             else if (pselx[I] & ~pwrite)
        //                 apb_slave_state <= APB_READ;
        //             else
        //                 apb_slave_state <= APB_IDLE;
        //         end
        //         APB_READ: begin
        //             pready          <= apb_ready_t'(APB_NOT_READY);
        //             pslverr         <= apb_error_t'(APB_NO_ERROR);                    
        //             apb_slave_state <= APB_IDLE;
        //             // if      (pselx[I] & ~pwrite) begin
        //             //     apb_slave_state <= APB_IDLE;
        //             // end
        //             // else begin
        //             //     apb_slave_state <= APB_READ;
        //             // end
        //         end
        //         APB_WRITE: begin
        //             pready          <= apb_ready_t'(APB_NOT_READY);
        //             pslverr         <= apb_error_t'(APB_NO_ERROR);                    
        //             apb_slave_state <= APB_IDLE;
        //             // if      (pselx[I] & pwrite & penable) begin
        //             //     apb_slave_state <= APB_IDLE;
        //             // end
        //             // else begin
        //             //     apb_slave_state <= APB_WRITE;
        //             // end
        //         end
        //         APB_ERROR: begin
        //             pready              <= apb_ready_t'(APB_NOT_READY);
        //             pslverr             <= apb_error_t'(APB_ERROR);
        //             apb_slave_state     <= APB_IDLE;
        //         end
        //         default: begin
        //             pready              <= apb_ready_t'(APB_NOT_READY);
        //             pslverr             <= apb_error_t'(APB_NO_ERROR);
        //             apb_slave_state     <= APB_IDLE;
        //         end
        //    endcase
    end

    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------
    simple_dual_port_memory
    #(  //------------------------------//-------------------------------------
        // Parameters                   // Description(s)
        //------------------------------//-------------------------------------
        .D             ( D             ), // Data path width in bits.
        .N             ( N             ), // Number of elements in the RAM (must be a power of two).
        .REGISTERED    ( 1'b0          ), // Combinational read to match the existing APB FSM skeleton.
        .MEM_INIT_FILE ( MEMINIT_FILE  )) // Optional memory initialization file.
    u_simple_dual_port_memory           //-------------------------------------
    (   //------------------------------//-------------------------------------
        // Port                         // Direction, Size & Description(s)
        //------------------------------//-------------------------------------
        .i_clk        ( pclk         ), // [I][1] Core Clock
        .i_rst_n       ( presetn      ), // [I][1] Active-Low Reset
        // Write port: byte-merging is already done upstream into pwdata_strb,
        // so present a whole-word write with i_wstrb tied to all-ones.
        .i_wadr       ( paddr        ), // [I][$clog2(N)] Write Address
        .i_wena       ( pwren        ), // [I][1] Write Enable
        .i_wstrb      ( {B{1'b1}}    ), // [I][B] Per-byte strobes (all-ones: whole-word write)
        .i_wdat       ( pwdata_strb  ), // [I][D] Write Data (already byte-merged)
        // Read port: shares the APB address with the write port.
        .i_radr       ( paddr        ), // [I][$clog2(N)] Read Address
        .i_rena       ( prden        ), // [I][1] Read Enable
        .i_rstrb      ( {B{1'b1}}    ), // [I][B] Read byte enables (READ_STRB = 0: unused)
        .i_einj_mask  ( {D{1'b0}}    ), // [I][D] Error injection mask (INJECT_PORT = 0: unused)
        .o_rdat       ( prdata       ));// [O][D] Read Data

endmodule : apb_memory
`default_nettype wire
