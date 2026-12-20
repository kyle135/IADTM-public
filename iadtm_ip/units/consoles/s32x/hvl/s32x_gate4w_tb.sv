// Author: Kyle D. Gilsdorf
// s32x_gate4_tb with a slow cartridge and a DDR of varying latency.
`timescale 1ns/1ps
module s32x_gate4w_tb;
    s32x_gate4_tb #( .WAITS ( 1'b1 ), .NAME ( "s32x_gate4w_tb" ) ) u_tb ();
endmodule
