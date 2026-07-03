//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  File:        sms_ram_dp.sv
//  Module:      sms_ram_dp
//  Description:
//      Simple synchronous dual-port RAM wrapper used by SMS VDP paths.
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_ram_dp
#(
    parameter int DATA_W = 8,
    parameter int ADDR_W = 14,
    parameter int DEPTH  = (1 << ADDR_W)
)
(
    input  wire              i_clk,
    input  wire              i_we_a,
    input  wire [ADDR_W-1:0] i_addr_a,
    input  wire [DATA_W-1:0] i_wdata_a,
    output logic [DATA_W-1:0] o_rdata_a,

    input  wire              i_we_b,
    input  wire [ADDR_W-1:0] i_addr_b,
    input  wire [DATA_W-1:0] i_wdata_b,
    output logic [DATA_W-1:0] o_rdata_b
);

    (* ramstyle = "M9K" *) logic [DATA_W-1:0] r_mem [0:DEPTH-1];

    always_ff @(posedge i_clk) begin
        if (i_we_a) begin
            r_mem[i_addr_a] <= i_wdata_a;
        end
        o_rdata_a <= r_mem[i_addr_a];

        if (i_we_b) begin
            r_mem[i_addr_b] <= i_wdata_b;
        end
        o_rdata_b <= r_mem[i_addr_b];
    end

endmodule : sms_ram_dp
`default_nettype wire
