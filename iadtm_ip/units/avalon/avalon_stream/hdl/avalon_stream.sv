//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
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
#(  //--------------------------------------//------------------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//------------------------------------------
    parameter int DW = 64,                  // Data width in bits
    parameter int CH = 0,                   // Channel width (0 = omit)
    parameter int EW = 0                    // Error width (0 = omit)
)  (//--------------------------------------//------------------------------------------
    // Global Signals                       // Description(s)
    //--------------------------------------//------------------------------------------
    input  wire           clk,              // Clock
    input  wire           reset,            // Synchronous reset (active high)

    //--------------------------------------//------------------------------------------
    // Avalon-ST Source (output side)       // Description(s)
    //--------------------------------------//------------------------------------------
    output reg  [DW-1:0]  src_data,         // Source data payload
    output reg            src_valid,        // Source data valid
    input  wire           src_ready,        // Sink back-pressure
    output reg            src_startofpacket,// Start-of-packet
    output reg            src_endofpacket,  // End-of-packet
    output reg  [(CH>0 ? CH : 1)-1:0] src_channel, // Channel select (present when CH>0)
    output reg  [(EW>0 ? EW : 1)-1:0] src_error,   // Error flags   (present when EW>0)

    //--------------------------------------//------------------------------------------
    // Avalon-ST Sink (input side)          // Description(s)
    //--------------------------------------//------------------------------------------
    input  wire [DW-1:0]  snk_data,         // Sink data payload
    input  wire           snk_valid,        // Sink data valid
    output wire           snk_ready,        // Back-pressure to upstream
    input  wire           snk_startofpacket,// Start-of-packet
    input  wire           snk_endofpacket,  // End-of-packet

    //--------------------------------------//------------------------------------------
    // Internal FIFO-style Write Interface  // Description(s)
    //--------------------------------------//------------------------------------------
    input  wire [DW-1:0]  fifo_rdata,       // Data from upstream FIFO read port
    input  wire           fifo_empty,       // Upstream FIFO empty flag
    output wire           fifo_rena,        // FIFO read enable (asserted when source fires)

    //--------------------------------------//------------------------------------------
    // Internal FIFO-style Read Interface   // Description(s)
    //--------------------------------------//------------------------------------------
    output reg  [DW-1:0]  fifo_wdata,       // Data to downstream FIFO write port
    output reg            fifo_wena,        // FIFO write enable
    input  wire           fifo_full         // Downstream FIFO full flag
);

    //-----------------------------------------------------------------------------------
    // Avalon-ST Source
    // When the upstream FIFO is not empty and the downstream sink is ready, present
    // data and assert valid. The startofpacket / endofpacket / channel / error signals
    // are placeholder-driven here; override for packet-framed applications.
    //-----------------------------------------------------------------------------------
    assign fifo_rena = src_ready && !fifo_empty;

    always_ff @(posedge clk) begin : SRC_LOGIC
        if (reset) begin
            src_data         <= '0;
            src_valid        <= 1'b0;
            src_startofpacket <= 1'b0;
            src_endofpacket  <= 1'b0;
            src_channel      <= '0;
            src_error        <= '0;
        end else begin
            if (!fifo_empty && src_ready) begin
                src_data         <= fifo_rdata;
                src_valid        <= 1'b1;
                src_startofpacket <= 1'b0; // Override for packet framing
                src_endofpacket  <= 1'b0; // Override for packet framing
                src_channel      <= '0;
                src_error        <= '0;
            end else if (src_ready) begin
                src_valid        <= 1'b0;
            end
        end
    end : SRC_LOGIC

    //-----------------------------------------------------------------------------------
    // Avalon-ST Sink
    // Accept data whenever the downstream FIFO is not full.
    // snk_ready stays de-asserted while fifo_full (back-pressure to upstream).
    //-----------------------------------------------------------------------------------
    assign snk_ready = !fifo_full;

    always_ff @(posedge clk) begin : SNK_LOGIC
        if (reset) begin
            fifo_wdata <= '0;
            fifo_wena  <= 1'b0;
        end else begin
            fifo_wena  <= snk_valid && !fifo_full;
            fifo_wdata <= snk_data;
        end
    end : SNK_LOGIC

endmodule : avalon_stream
`default_nettype wire
