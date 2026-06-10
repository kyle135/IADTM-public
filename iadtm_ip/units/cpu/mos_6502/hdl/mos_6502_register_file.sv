//------------------------------------------------------------------------------
// Module: mos_6502_register_file
// Description: A/X/Y/SP/P register storage stub.
//------------------------------------------------------------------------------
`default_nettype wire
module mos_6502_register_file
#(
    parameter int D = 8
) (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_we_a,
    input  wire         i_we_x,
    input  wire         i_we_y,
    input  wire         i_we_sp,
    input  wire         i_we_p,
    input  wire [D-1:0] i_a,
    input  wire [D-1:0] i_x,
    input  wire [D-1:0] i_y,
    input  wire [D-1:0] i_sp,
    input  wire [D-1:0] i_p,
    output reg  [D-1:0] o_a,
    output reg  [D-1:0] o_x,
    output reg  [D-1:0] o_y,
    output reg  [D-1:0] o_sp,
    output reg  [D-1:0] o_p
);

    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            o_a  <= '0;
            o_x  <= '0;
            o_y  <= '0;
            o_sp <= 8'hFD;
            o_p  <= 8'h24;
        end else begin
            if (i_we_a)
                o_a <= i_a;
            if (i_we_x)
                o_x <= i_x;
            if (i_we_y)
                o_y <= i_y;
            if (i_we_sp)
                o_sp <= i_sp;
            if (i_we_p)
                o_p <= i_p;
        end

endmodule : mos_6502_register_file
`default_nettype wire
