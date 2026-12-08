//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        avalon_memory_mapped.sv
// Module:      avalon_memory_mapped
// Description: Avalon Memory-Mapped (Avalon-MM) slave with a small internal register
//              file.  Implements the fixed-latency (LATENCY=1) Avalon-MM slave protocol:
//              address/byteenable/read/write presented; readdatavalid asserted one cycle
//              later; waitrequest deasserted (slave always ready).
//
//              Intel/Altera Avalon Interface Specification §3.
//
// Parameters:
//   AW      — Address bus width (selects 2**AW 32-bit registers)
//   DW      — Data bus width in bits (default 32)
//   LATENCY — Fixed read latency in cycles (default 1)
//---------------------------------------------------------------------------------------
`default_nettype none
module avalon_memory_mapped
#(  parameter integer AW      = 4,
    parameter integer DW      = 32,
    parameter integer LATENCY = 1
)  (input  wire           clk,
    input  wire           reset,
    input  wire [AW-1:0]  address,
    input  wire           read,
    input  wire           write,
    input  wire [DW-1:0]  writedata,
    input  wire [DW/8-1:0] byteenable,
    output reg  [DW-1:0]  readdata,
    output reg            readdatavalid,
    output wire           waitrequest
);

    localparam integer NREGS = 1 << AW;

    reg [DW-1:0] regs [0:NREGS-1];

    assign waitrequest = 1'b0;

    // Write port
    integer wr_i;
    integer wr_b;
    always @(posedge clk) begin
        if (reset) begin
            for (wr_i = 0; wr_i < NREGS; wr_i = wr_i + 1)
                regs[wr_i] <= {DW{1'b0}};
        end else if (write) begin
            for (wr_b = 0; wr_b < DW/8; wr_b = wr_b + 1) begin
                if (byteenable[wr_b])
                    regs[address][wr_b*8 +: 8] <= writedata[wr_b*8 +: 8];
            end
        end
    end

    // Read port
    generate
        if (LATENCY == 1) begin : GEN_LAT1
            always @(posedge clk) begin
                readdatavalid <= 1'b0;
                if (reset) begin
                    readdata      <= {DW{1'b0}};
                    readdatavalid <= 1'b0;
                end else if (read) begin
                    readdata      <= regs[address];
                    readdatavalid <= 1'b1;
                end
            end
        end else begin : GEN_LAT2
            reg            rd_pipe;
            reg [DW-1:0]   rd_data_pipe;
            always @(posedge clk) begin
                if (reset) begin
                    rd_pipe       <= 1'b0;
                    rd_data_pipe  <= {DW{1'b0}};
                    readdata      <= {DW{1'b0}};
                    readdatavalid <= 1'b0;
                end else begin
                    rd_pipe       <= read;
                    rd_data_pipe  <= regs[address];
                    readdata      <= rd_data_pipe;
                    readdatavalid <= rd_pipe;
                end
            end
        end
    endgenerate

endmodule : avalon_memory_mapped
`default_nettype wire
