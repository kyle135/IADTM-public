//------------------------------------------------------------------------------
// Module: mos_6502_bus_interface
// Description: External bus pin mapping stub.
//------------------------------------------------------------------------------
`default_nettype wire
module mos_6502_bus_interface
#(
    parameter int A = 16,
    parameter int D = 8
) (
    input  wire [A-1:0] i_addr,
    input  wire [D-1:0] i_write_data,
    input  wire         i_mem_read,
    input  wire         i_mem_write,
    input  wire [D-1:0] i_read_data,
    output wire [A-1:0] o_addr,
    output wire [D-1:0] o_write_data,
    output wire         o_rd_wr_n,
    output wire [D-1:0] o_data_to_cpu
);

    assign o_addr       = i_addr;
    assign o_write_data = i_write_data;
    // 6502 R/W pin: high=read or idle, low=write.
    assign o_rd_wr_n    = ~i_mem_write;
    assign o_data_to_cpu = i_read_data;

endmodule : mos_6502_bus_interface
`default_nettype wire
