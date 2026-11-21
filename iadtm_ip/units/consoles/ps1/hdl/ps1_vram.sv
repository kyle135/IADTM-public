//---------------------------------------------------------------------------------------
// File Name: ps1_vram.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 GPU VRAM
//      1 MB as 1024 x 512 16-bit pixels, addressed {y[8:0], x[9:0]}, with one write
//      port and one synchronous read port (read data the cycle after the address).
//      Its own module so a board can put it in external memory; on chip it is 256
//      RAMB36 (HW-020). Contents start at 0 and reset does not clear them.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_vram
(
    input  wire         i_clk,          // System clock
    input  wire         i_we,           // Write enable
    input  wire  [18:0] i_waddr,        // Write address {y, x}
    input  wire  [15:0] i_wdat,         // Write data
    input  wire         i_re,           // Read enable
    input  wire  [18:0] i_raddr,        // Read address {y, x}
    output logic [15:0] o_rdat          // Read data, the cycle after i_re
);

    logic [15:0] r_mem [0:524287];

    initial begin
        for (int i = 0; i < 524288; i++) r_mem[i] = 16'd0;
    end

    always_ff @(posedge i_clk) begin
        if (i_we) r_mem[i_waddr] <= i_wdat;
        if (i_re) o_rdat <= r_mem[i_raddr];
    end

endmodule : ps1_vram
`default_nettype wire
