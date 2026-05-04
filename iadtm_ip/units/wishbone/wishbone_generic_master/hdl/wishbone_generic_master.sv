

// BYTE(N) 8-bit An 8-bit BYTE transfer at address ‘N’.
// WORD(N) 16-bit A 16-bit WORD transfer at address ‘N’.
// DWORD(N) 32-bit A 32-bit Double WORD transfer at address ‘N’.
// QWORD(N) 64-bit A 64-bit Quadruple WORD transfer at address ‘N’.

`default_nettype none
module wishbone_generic_master
#(  //----------------------------------------//-------------------------------
    // Parameter(s)                           // Description(s)
    //----------------------------------------//-------------------------------
    parameter integer D                 = 32, //
    parameter integer B                 = D/8,//
    parameter bit     BURST_ENABLE      = 1,  //
    parameter bit     PIPE_LINE_ENABLED = 1   //                                         
)  (//----------------------------------------//-------------------------------
    // Global Signals                         //
    //----------------------------------------//-------------------------------
    input  wire         clk_i, // 
    input  wire         rst_i, //
    //----------------------------------------------
    // Master Interface
    //----------------------------------------------
    output wire [D-1:0] addr_o,   // Address output array
    input  wire [D-1:0] dat_i,    //
    output wire [D-1:0] dat_o,    //
    output wire         we_o,     // Indicates whether the current local bus cycle is a READ or WRITE cycle. The signal is negated during READ cycles, and is asserted during WRITE cycles.
    input  wire         err_i,    //
    output wire         lock_o,   //
    input  wire         stall_i,  // If true, indicates that the current slave is not able to accept the transfer in the transaction queue.
    input  wire         rty_i,    //
    output wire [B-1:0] sel_o,    // Indicates which bytes contain valid data.
    output wire         stb_o,    // Indicates a valid data transfer cycle
    input  wire         ack_i,    // Indicates the termination of a normal bus cycle by slave device.
    output wire         cyc_o,    // Indicates that a valid bus cycle is in progress
    output wire         taga_o,   // Address tag type (qualified by stb_o).
    input  wire         tagc_o    // Cycle type tag (qualified by cyc_o).
);



endmodule : wishbone_generic_master
`default_nettype wire
