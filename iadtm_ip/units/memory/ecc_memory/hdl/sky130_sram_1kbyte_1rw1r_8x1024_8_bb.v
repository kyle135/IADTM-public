// Author: Kyle D. Gilsdorf
`default_nettype none
(* blackbox *) module sky130_sram_1kbyte_1rw1r_8x1024_8 (
    input  wire       clk0,
    input  wire       csb0,
    input  wire       web0,
    input  wire       wmask0,
    input  wire [9:0] addr0,
    input  wire [7:0] din0,
    output wire [7:0] dout0,
    input  wire       clk1,
    input  wire       csb1,
    input  wire [9:0] addr1,
    output wire [7:0] dout1
);
endmodule
`default_nettype wire
