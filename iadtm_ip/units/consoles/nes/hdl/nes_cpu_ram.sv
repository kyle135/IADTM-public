// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_cpu_ram.sv
//  Module:      nes_cpu_ram
//  Description: NES CPU RAM model
//
//      2 KB work RAM with a synchronous read and write, both on the falling
//      edge of i_clk (the CPU clock). The CPU drives its address after the
//      rising edge; the RAM samples it half a cycle later and its output is
//      valid before the next rising edge, where the 6502 core takes read data.
//      A read therefore returns data in the same CPU cycle, as the 2A03's
//      asynchronous work RAM does, while the array stays a block RAM (M9K or
//      RAMB16) with an unreset output register.
//---------------------------------------------------------------------------------------
`default_nettype none
module nes_cpu_ram
(   //----------------------------------------------//-----------------------------------
    // Global Signals                               // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire        i_clk,                       // Clock
    input  wire        i_rst_n,                     // Reset (active low)
    //----------------------------------------------//-----------------------------------
    // Write Signals                                // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire [10:0] i_wr_adr,                    // Write address
    input  wire        i_wr,                        // Write enable
    input  wire [7:0]  i_wdat,                      // Write data
    //----------------------------------------------//-----------------------------------
    // Read Signals                                 // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire [10:0] i_rd_adr,                    // Read address
    output wire [7:0]  o_rdat                       // Read data
);
`ifdef XILINX_ISE
    wire unused_rd_parity;
    wire [7:0] unused_wr_dat;
    wire unused_wr_parity;

    RAMB16_S9_S9
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .WRITE_MODE_A ( "READ_FIRST"     ), // Write mode for port A
        .WRITE_MODE_B ( "READ_FIRST"     )) // Write mode for port B
    ram_inst
    (   //----------------------------------//-------------------------------------------
        // Port A                           // Size & Descriptions
        //----------------------------------//-------------------------------------------
        .CLKA         ( ~i_clk           ), // [ 1] Clock (falling edge of the CPU clock)
        .ENA          ( 1'b1             ), // [ 1] Enable
        .SSRA         ( 1'b0             ), // [ 1] Synchronous Set/Reset
        .WEA          ( 1'b0             ), // [ 1] Write Enable
        .ADDRA        ( i_rd_adr         ), // [12] Address
        .DIA          ( 8'h00            ), // [ 8] Data Input
        .DIPA         ( 1'b0             ), // [ 1] Parity Input
        .DOA          ( o_rdat           ), // [ 8] Data Output
        .DOPA         ( unused_rd_parity ), // [ 1] Parity Output
        //----------------------------------//-------------------------------------------
        // Port B                           // Size & Descriptions
        //----------------------------------//-------------------------------------------
        .CLKB         ( ~i_clk           ), // [ 1] Clock (falling edge of the CPU clock)
        .ENB          ( i_wr             ), // [ 1] Enable
        .SSRB         ( 1'b0             ), // [ 1] Synchronous Set/Reset
        .WEB          ( i_wr             ), // [ 1] Write Enable
        .ADDRB        ( i_wr_adr         ), // [12] Address
        .DIB          ( i_wdat           ), // [ 8] Data Input
        .DIPB         ( 1'b0             ), // [ 1] Parity Input
        .DOB          ( unused_wr_dat    ), // [ 8] Data Output
        .DOPB         ( unused_wr_parity ));// [ 1] Parity Output
`else
    reg [7:0] mem [0:2047];
    reg [7:0] rdata;

    assign o_rdat = rdata;

    wire unused_rst_n = i_rst_n;

    always @(negedge i_clk) begin
        rdata <= mem[i_rd_adr];
        if (i_wr)
            mem[i_wr_adr] <= i_wdat;
    end
`endif
endmodule
`default_nettype wire
