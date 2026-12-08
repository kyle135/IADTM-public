//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        avalon_stream.sv
// Module:      avalon_stream
// Description: Avalon Streaming (Avalon-ST) source/sink pair.
//              Implements two logical components in one module:
//                - SOURCE: receives data from an internal FIFO-style interface and
//                  drives an Avalon-ST source port.
//                - SINK:   receives Avalon-ST data and writes to an internal FIFO-style
//                  interface.
//              Intel/Altera Avalon Interface Specification §4.
//
// Parameters:
//   DW      — Data bus width in bits (default 64)
//   CH      — Channel width in bits (0 = no channel signal)
//   EW      — Error indicator width in bits (0 = no error signal)
//---------------------------------------------------------------------------------------
`default_nettype none
module avalon_stream
#(  parameter integer DW = 64,
    parameter integer CH = 0,
    parameter integer EW = 0
)  (input  wire           clk,
    input  wire           reset,
    output reg  [DW-1:0]  src_data,
    output reg            src_valid,
    input  wire           src_ready,
    output reg            src_startofpacket,
    output reg            src_endofpacket,
    output reg  [(CH>0 ? CH : 1)-1:0] src_channel,
    output reg  [(EW>0 ? EW : 1)-1:0] src_error,
    input  wire [DW-1:0]  snk_data,
    input  wire           snk_valid,
    output wire           snk_ready,
    input  wire           snk_startofpacket,
    input  wire           snk_endofpacket,
    input  wire [DW-1:0]  fifo_rdata,
    input  wire           fifo_empty,
    output wire           fifo_rena,
    output reg  [DW-1:0]  fifo_wdata,
    output reg            fifo_wena,
    input  wire           fifo_full
);

    assign fifo_rena = src_ready && !fifo_empty;

    always @(posedge clk) begin
        if (reset) begin
            src_data          <= {DW{1'b0}};
            src_valid         <= 1'b0;
            src_startofpacket <= 1'b0;
            src_endofpacket   <= 1'b0;
            src_channel       <= {(CH>0 ? CH : 1){1'b0}};
            src_error         <= {(EW>0 ? EW : 1){1'b0}};
        end else begin
            if (!fifo_empty && src_ready) begin
                src_data          <= fifo_rdata;
                src_valid         <= 1'b1;
                src_startofpacket <= 1'b0;
                src_endofpacket   <= 1'b0;
                src_channel       <= {(CH>0 ? CH : 1){1'b0}};
                src_error         <= {(EW>0 ? EW : 1){1'b0}};
            end else if (src_ready) begin
                src_valid <= 1'b0;
            end
        end
    end

    assign snk_ready = !fifo_full;

    always @(posedge clk) begin
        if (reset) begin
            fifo_wdata <= {DW{1'b0}};
            fifo_wena  <= 1'b0;
        end else begin
            fifo_wena  <= snk_valid && !fifo_full;
            fifo_wdata <= snk_data;
        end
    end

endmodule : avalon_stream
`default_nettype wire
