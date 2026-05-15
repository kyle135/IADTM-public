// Company:    It's All Digital To Me
// Module:     sram_memory_interface
// NOTE: Original design was authored in VHDL (library IEEE). Body replaced with
//       SystemVerilog stub. See endmodule comment for details.
`default_nettype none

module sram_memory_interface
#(
    parameter ADDR_WIDTH = 26,
    parameter DATA_WIDTH = 16
)  (//----------------------------------------------//------------------------
    // Clock and Reset(s)                           //
    //----------------------------------------------//------------------------
    output wire                  clk_o,             //
    //----------------------------------------------//-------------------------------
    //
    //----------------------------------------------//-------------------------------
    output wire [ADDR_WIDTH-1:0] addr_o,            //
    output wire                  addr_valid_o,      //
    output wire                  cntl_reg_enable_o, //
    output wire                  chip_enable_o,     //
    output wire                  output_enable_o,   //
    output wire                  write_en_o,        //
    output wire                  lower_byte_en_o,   //
    output wire                  upper_byte_en_o,   //
    inout  wire [DATA_WIDTH-1:0] data_io,           //
    input  wire                  wait_i,            //
    //----------------------------------------------//----------------------------------
    //
    //----------------------------------------------//---------------------------------------
    input  wire                  clk_i ,              //
    input  wire [ADDR_WIDTH-1:0] addr_i,              //
    input  wire                  we_i,                //
    input  wire [DATA_WIDTH-1:0] data_i,              //
    output wire [DATA_WIDTH-1:0] data_o,             //
    input  wire                  go_i                // When ready to use, set to 1 for one cycle (max 90 ns) then bring down.  
    //                                              // when go_i is high it will read or write otherwise it will be idle.
);


// NOTE: Original design body was written in VHDL and has been replaced with a
//       SystemVerilog stub. The VHDL described a state-machine-based SRAM controller
//       (read/write every ~100 ns with go_i strobe). A full SV re-implementation is a
//       future TODO.

    // Pass-through stub — drives safe defaults until the state machine is implemented.
    assign clk_o             = clk_i;
    assign addr_o            = addr_i;
    assign addr_valid_o      = go_i;
    assign cntl_reg_enable_o = 1'b0;
    assign chip_enable_o     = go_i;
    assign output_enable_o   = go_i & ~we_i;
    assign write_en_o        = go_i &  we_i;
    assign lower_byte_en_o   = go_i;
    assign upper_byte_en_o   = go_i;
    assign data_o            = we_i ? {DATA_WIDTH{1'b0}} : data_io;
    assign data_io           = we_i ? data_i : {DATA_WIDTH{1'bz}};

endmodule : sram_memory_interface
`default_nettype wire
