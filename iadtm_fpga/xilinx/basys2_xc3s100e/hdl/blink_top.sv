// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Minimal Basys2 bring-up design: a free-running counter fanned out to the LEDs.
// Only exists to prove the board can be programmed (JTAG chain, PART, pinout).
//---------------------------------------------------------------------------------------
`default_nettype none
module blink_top
(
    input  wire       i_clk,   // 50 MHz clock input
    input  wire [3:0] btn,     // Buttons (btn[3] used as active-high reset)
    output wire [7:0] led      // LEDs
);

    localparam integer COUNT_WIDTH = 26;   // ~0.7 Hz toggle on led[7] at 50 MHz

    reg [COUNT_WIDTH-1:0] r_count = '0;

    always @(posedge i_clk or posedge btn[3]) begin
        if (btn[3]) r_count <= '0;
        else        r_count <= r_count + 1'b1;
    end

    assign led = r_count[COUNT_WIDTH-1 -: 8];

endmodule
