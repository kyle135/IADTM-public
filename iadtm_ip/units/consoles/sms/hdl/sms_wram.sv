// Author: Kyle D. Gilsdorf
`default_nettype none
module sms_wram (
    input  wire        i_clk,
    input  wire [12:0] i_addr,
    input  wire        i_write,
    input  wire [7:0]  i_wdata,
    output wire [7:0]  o_rdata
);
`ifdef XILINX_ISE
`define SMS_WRAM_LANE(INDEX, HIGH, LOW) \
    RAMB16_S2 \
    #(  .WRITE_MODE ( "READ_FIRST" )) \
    ram_lane_``INDEX \
    (   .CLK        ( i_clk             ), \
        .EN         ( 1'b1              ), \
        .SSR        ( 1'b0              ), \
        .WE         ( i_write           ), \
        .ADDR       ( i_addr            ), \
        .DI         ( i_wdata[HIGH:LOW] ), \
        .DO         ( o_rdata[HIGH:LOW] ));

    `SMS_WRAM_LANE(0, 1, 0)
    `SMS_WRAM_LANE(1, 3, 2)
    `SMS_WRAM_LANE(2, 5, 4)
    `SMS_WRAM_LANE(3, 7, 6)
`undef SMS_WRAM_LANE
`else
    reg [7:0] mem [0:8191];
    reg [7:0] rdata;

    assign o_rdata = rdata;

    always @(posedge i_clk) begin
        rdata <= mem[i_addr];
        if (i_write)
            mem[i_addr] <= i_wdata;
    end
`endif
endmodule
`default_nettype wire
