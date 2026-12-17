// Author: Kyle D. Gilsdorf
`default_nettype none
module sms_vram (
    input  wire        i_clk,
    input  wire [13:0] i_cpu_addr,
    input  wire        i_cpu_write,
    input  wire [7:0]  i_cpu_wdata,
    output wire [7:0]  o_cpu_rdata,
    input  wire [13:0] i_render_addr,
    output wire [7:0]  o_render_rdata
);
`ifdef XILINX_ISE
`define SMS_VRAM_BIT(INDEX) \
    RAMB16_S1_S1 \
    #(  .WRITE_MODE_A ( "READ_FIRST" ), \
        .WRITE_MODE_B ( "READ_FIRST" )) \
    ram_bit_``INDEX \
    (   .CLKA         ( i_clk                  ), \
        .ENA          ( 1'b1                   ), \
        .SSRA         ( 1'b0                   ), \
        .WEA          ( i_cpu_write            ), \
        .ADDRA        ( i_cpu_addr             ), \
        .DIA          ( i_cpu_wdata[INDEX]     ), \
        .DOA          ( o_cpu_rdata[INDEX]     ), \
        .CLKB         ( i_clk                  ), \
        .ENB          ( 1'b1                   ), \
        .SSRB         ( 1'b0                   ), \
        .WEB          ( 1'b0                   ), \
        .ADDRB        ( i_render_addr          ), \
        .DIB          ( 1'b0                   ), \
        .DOB          ( o_render_rdata[INDEX]  ));

    `SMS_VRAM_BIT(0)
    `SMS_VRAM_BIT(1)
    `SMS_VRAM_BIT(2)
    `SMS_VRAM_BIT(3)
    `SMS_VRAM_BIT(4)
    `SMS_VRAM_BIT(5)
    `SMS_VRAM_BIT(6)
    `SMS_VRAM_BIT(7)
`undef SMS_VRAM_BIT
`else
    true_dual_port_memory #(
        .D(8),
        .N(16384),
        .A(14),
        .REGISTERED(1),
        .RESET_RDAT(0)
    ) ram_inst (
        .i_aclk(i_clk),
        .i_arst_n(1'b1),
        .i_aadr(i_cpu_addr),
        .i_aena(1'b1),
        .i_awena(i_cpu_write),
        .i_awstrb(1'b1),
        .i_awdat(i_cpu_wdata),
        .o_ardat(o_cpu_rdata),
        .i_bclk(i_clk),
        .i_brst_n(1'b1),
        .i_badr(i_render_addr),
        .i_bena(1'b1),
        .i_bwena(1'b0),
        .i_bwstrb(1'b0),
        .i_bwdat(8'h00),
        .o_brdat(o_render_rdata)
    );
`endif
endmodule
`default_nettype wire
