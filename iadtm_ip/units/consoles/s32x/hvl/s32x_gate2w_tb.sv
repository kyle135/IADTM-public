// Author: Kyle D. Gilsdorf
// s32x_gate2_tb with a slow cartridge, a DDR of varying latency and loaded boot ROMs.
`timescale 1ns/1ps
module s32x_gate2w_tb;
    s32x_gate2_tb #( .WAITS ( 1'b1 ), .NAME ( "s32x_gate2w_tb" ) ) u_tb ();
endmodule
