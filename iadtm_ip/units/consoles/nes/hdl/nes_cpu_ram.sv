`default_nettype none
module nes_cpu_ram (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire [10:0] i_read_addr,
    input  wire [10:0] i_write_addr,
    input  wire        i_write,
    input  wire [7:0]  i_wdata,
    output wire [7:0]  o_rdata
);
`ifdef XILINX_ISE
    wire unused_read_parity;
    wire [7:0] unused_write_data;
    wire unused_write_parity;

    RAMB16_S9_S9
    #(  .WRITE_MODE_A ( "READ_FIRST" ),
        .WRITE_MODE_B ( "READ_FIRST" ))
    ram_inst
    (   .CLKA  ( i_clk               ),
        .ENA   ( 1'b1                ),
        .SSRA  ( !i_rst_n             ),
        .WEA   ( 1'b0                ),
        .ADDRA ( i_read_addr         ),
        .DIA   ( 8'h00               ),
        .DIPA  ( 1'b0                ),
        .DOA   ( o_rdata             ),
        .DOPA  ( unused_read_parity  ),
        .CLKB  ( i_clk               ),
        .ENB   ( i_write             ),
        .SSRB  ( 1'b0                ),
        .WEB   ( i_write             ),
        .ADDRB ( i_write_addr        ),
        .DIB   ( i_wdata             ),
        .DIPB  ( 1'b0                ),
        .DOB   ( unused_write_data   ),
        .DOPB  ( unused_write_parity ));
`else
    reg [7:0] mem [0:2047];
    reg [7:0] rdata;

    assign o_rdata = rdata;

    always @(posedge i_clk) begin
        if (!i_rst_n)
            rdata <= 8'h00;
        else begin
            rdata <= mem[i_read_addr];
            if (i_write)
                mem[i_write_addr] <= i_wdata;
        end
    end
`endif
endmodule
`default_nettype wire
