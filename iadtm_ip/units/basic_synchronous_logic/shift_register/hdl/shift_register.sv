
//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        shift_register.sv
// Module:      LeftShiftRegister
// Description: Parameterizable left-shift register (serial-in, parallel-out).
//              On each enabled clock edge the register shifts left one position,
//              inserting serial_in at bit 0.  When load is asserted the register
//              is loaded in parallel.  Active-high synchronous reset.
//---------------------------------------------------------------------------------------
`default_nettype none
module left_shift_register
#(  //------------------------------------------//---------------------------------------
    // Parameter(s)                             // Description(s)
    //------------------------------------------//---------------------------------------
    parameter int RW = 32                       // Register Width
)  (//------------------------------------------//---------------------------------------
    // Global Signals                           // Description(s)
    //------------------------------------------//---------------------------------------
    input   wire          clk,                  // Core Clock
    input   wire          rst,                  // Synchronous Reset (Active-High)
    //------------------------------------------//---------------------------------------
    // Control                                  // Description(s)
    //------------------------------------------//---------------------------------------
    input   wire          shift_en,             // Shift enable
    input   wire          load_en,              // Parallel load enable
    input   wire          serial_in,            // Serial data in (inserted at bit 0)
    input   wire [RW-1:0] parallel_in,          // Parallel data in
    //------------------------------------------//---------------------------------------
    // Output                                   // Description(s)
    //------------------------------------------//---------------------------------------
    output  wire [RW-1:0] parallel_out,         // Parallel data out
    output  wire          serial_out            // MSB (serial out for daisy-chaining)
);

    //-----------------------------------------------------------------------------------
    // Shift register
    //-----------------------------------------------------------------------------------
    reg [RW-1:0] shift_reg;

    always_ff @(posedge clk) begin : SHIFT_REG_BLOCK
        if (rst) begin : RESET_BLOCK
            shift_reg <= {RW{1'b0}};
        end : RESET_BLOCK
        else if (load_en) begin : LOAD_BLOCK
            shift_reg <= parallel_in;
        end : LOAD_BLOCK
        else if (shift_en) begin : SHIFT_BLOCK
            // Left shift: MSB falls off, serial_in enters at bit 0
            shift_reg <= {shift_reg[RW-2:0], serial_in};
        end : SHIFT_BLOCK
    end : SHIFT_REG_BLOCK

    assign parallel_out = shift_reg;
    assign serial_out   = shift_reg[RW-1];

endmodule : left_shift_register
`default_nettype wire


);