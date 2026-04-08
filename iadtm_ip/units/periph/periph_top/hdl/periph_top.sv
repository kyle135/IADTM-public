`timescale 1ns / 1ps
//============================================================================
// Module:  periph_top
// Description: Peripheral Subsystem Top-Level (AHB Slave)
//
// Receives the CPU p_* AHB master port and decodes it to individual
// peripheral slaves within the 64 KB peripheral window.
//
// Address map  (CPU data-bus decoder puts this at 0x1000_0000..0x1000_FFFF):
//   Offset 0x0000..0x003F   GPIO     64 B  (stub)
//   Offset 0x0040..0x007F   UART0    64 B  (stub)
//   Offset 0x0080..0x00BF   Timer0   64 B  (stub)
//   Offset 0x00C0..0xFFFF   Reserved
//
// All peripheral slaves are stubbed (HRDATA = 0, HREADY = 1).
// Replace each stub instantiation with a real AHB slave IP and update
// the address decoder sel_* signals accordingly.
//============================================================================

module periph_top
#(  //-------------------------------//------------------------------------------------
    // Parameters                    // Descriptions
    //-------------------------------//------------------------------------------------
    parameter int A = 32,            // AHB address width
    parameter int D = 32             // AHB data width
)(  //-------------------------------//------------------------------------------------
    // Global Signals                // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire         clk,         // System clock (same domain as CPU complex)
    input  wire         rstn,        // Active-low asynchronous reset
    //-------------------------------//------------------------------------------------
    // AHB Slave Port (from CPU p_*) // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire         HSEL,        // Peripheral window select, active high
    input  wire         HWRITE,      // Write enable, active high
    input  wire [  1:0] HTRANS,      // Transfer type (IDLE/BUSY/NONSEQ/SEQ)
    input  wire [  2:0] HSIZE,       // Transfer size (0=8-bit, 1=16-bit, 2=32-bit)
    input  wire [A-1:0] HADDR,       // Transfer address
    input  wire [D-1:0] HWDATA,      // Write data from CPU
    output wire [D-1:0] HRDATA,      // Read data to CPU
    output wire         HREADY       // Transfer complete, active high
);

    //-----------------------------------------------------------------------------------
    // Internal Signals — Address Decode
    //-----------------------------------------------------------------------------------
    // Peripheral select lines, decoded from HADDR[15:6]            //------------------
    wire        sel_gpio;            // HADDR[15:6] == 10'h000  →  0x0000..0x003F
    wire        sel_uart0;           // HADDR[15:6] == 10'h001  →  0x0040..0x007F
    wire        sel_timer0;          // HADDR[15:6] == 10'h002  →  0x0080..0x00BF
    // Per-peripheral response                                       //------------------
    wire [D-1:0] gpio_rdata;         // GPIO read data
    wire         gpio_hready;        // GPIO ready
    wire [D-1:0] uart0_rdata;        // UART0 read data
    wire         uart0_hready;       // UART0 ready
    wire [D-1:0] timer0_rdata;       // Timer0 read data
    wire         timer0_hready;      // Timer0 ready

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // Address decode (registered address phase — HADDR is stable one cycle before data)
    assign sel_gpio   = HSEL & (HADDR[15:6] == 10'h000); // 0x0000..0x003F
    assign sel_uart0  = HSEL & (HADDR[15:6] == 10'h001); // 0x0040..0x007F
    assign sel_timer0 = HSEL & (HADDR[15:6] == 10'h002); // 0x0080..0x00BF

    // Read-data mux — return data from the selected peripheral
    assign HRDATA = sel_gpio   ? gpio_rdata   :
                    sel_uart0  ? uart0_rdata  :
                    sel_timer0 ? timer0_rdata :
                    {D{1'b0}};

    // Ready — forward the selected peripheral's ready signal
    assign HREADY = sel_gpio   ? gpio_hready   :
                    sel_uart0  ? uart0_hready  :
                    sel_timer0 ? timer0_hready :
                    1'b1;               // Default: no peripheral selected, always ready

    //-----------------------------------------------------------------------------------
    // Module Instances — Peripheral Stubs
    //-----------------------------------------------------------------------------------
    // Replace each block below with a real AHB slave peripheral IP.
    // The instantiation interface should match:
    //   .clk      ( clk          )
    //   .rstn     ( rstn         )
    //   .HSEL     ( sel_<name>   )
    //   .HWRITE   ( HWRITE       )
    //   .HTRANS   ( HTRANS       )
    //   .HSIZE    ( HSIZE        )
    //   .HADDR    ( HADDR        )
    //   .HWDATA   ( HWDATA       )
    //   .HRDATA   ( <name>_rdata )
    //   .HREADY   ( <name>_hready)

    // GPIO stub (0x1000_0000..0x1000_003F)
    assign gpio_rdata  = {D{1'b0}};
    assign gpio_hready = 1'b1;

    // UART0 stub (0x1000_0040..0x1000_007F)
    assign uart0_rdata  = {D{1'b0}};
    assign uart0_hready = 1'b1;

    // Timer0 stub (0x1000_0080..0x1000_00BF)
    assign timer0_rdata  = {D{1'b0}};
    assign timer0_hready = 1'b1;

endmodule
