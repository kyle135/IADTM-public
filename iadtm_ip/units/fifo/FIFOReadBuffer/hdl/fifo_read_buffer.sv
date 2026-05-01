//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        fifo_read_buffer.sv
// Module:      fifo_read_buffer
// Description: FIFO Read Buffer — a two-entry elastic buffer that absorbs the one-cycle
//              read latency of an external synchronous FIFO and presents data on a
//              "look-ahead" (first-word fall-through / FWFT) interface.
//
//              Internally keeps one or two words pre-fetched so the consumer never sees
//              a latency bubble after the first word.  The consumer pops via (rd_en,
//              rd_data, rd_empty) on any clock where the buffer has data.
//
// Parameters:
//   DW      — Data width in bits
//   DEPTH   — Internal staging depth (1 or 2)
//---------------------------------------------------------------------------------------
`default_nettype none
module fifo_read_buffer
#(  //--------------------------------------//------------------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//------------------------------------------
    parameter int DW    = 32,               // Data width in bits
    parameter int DEPTH = 2                 // Staging depth (1 or 2)
)  (//--------------------------------------//------------------------------------------
    // Global Signals                       // Description(s)
    //--------------------------------------//------------------------------------------
    input  wire           clk,              // Clock
    input  wire           rstn,             // Reset (active low)

    //--------------------------------------//------------------------------------------
    // Upstream FIFO interface (raw latency) // Description(s)
    //--------------------------------------//------------------------------------------
    output reg            fifo_rena,        // FIFO read enable (initiates a fetch)
    input  wire [DW-1:0]  fifo_rdata,       // FIFO read data (valid one cycle after rena)
    input  wire           fifo_empty,       // FIFO empty flag

    //--------------------------------------//------------------------------------------
    // Consumer interface (FWFT / look-ahead)// Description(s)
    //--------------------------------------//------------------------------------------
    input  wire           rd_en,            // Consumer read enable
    output wire [DW-1:0]  rd_data,          // Data output (valid when !rd_empty)
    output wire           rd_empty          // Buffer empty — no data available
);

    //-----------------------------------------------------------------------------------
    // Two-entry buffer: slot[0] = head (presented to consumer), slot[1] = prefetch
    //-----------------------------------------------------------------------------------
    reg [DW-1:0] buf_data [0:1];
    reg [1:0]    buf_valid;         // One bit per slot
    reg          fetch_pending;     // A read was issued to FIFO; result expected next cycle

    assign rd_data  = buf_data[0];
    assign rd_empty = !buf_valid[0];

    //-----------------------------------------------------------------------------------
    // State machine
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rstn) begin : READ_BUFFER
        if (!rstn) begin
            buf_valid    <= 2'b00;
            buf_data[0]  <= '0;
            buf_data[1]  <= '0;
            fifo_rena    <= 1'b0;
            fetch_pending <= 1'b0;
        end else begin
            fifo_rena    <= 1'b0; // default: de-assert

            //----------------------------------------------------------------------
            // Absorb incoming FIFO read result
            //----------------------------------------------------------------------
            if (fetch_pending) begin
                if (!buf_valid[0]) begin
                    buf_data[0]  <= fifo_rdata;
                    buf_valid[0] <= 1'b1;
                end else begin
                    buf_data[1]  <= fifo_rdata;
                    buf_valid[1] <= 1'b1;
                end
                fetch_pending <= 1'b0;
            end

            //----------------------------------------------------------------------
            // Consumer pop: shift slot[1] → slot[0]
            //----------------------------------------------------------------------
            if (rd_en && buf_valid[0]) begin
                buf_data[0]  <= buf_data[1];
                buf_valid[0] <= buf_valid[1];
                buf_data[1]  <= '0;
                buf_valid[1] <= 1'b0;
            end

            //----------------------------------------------------------------------
            // Pre-fetch: initiate FIFO read when there is room and data available
            //----------------------------------------------------------------------
            if (!fifo_empty && !fetch_pending) begin
                // Room exists in slot[1] (or slot[0] will open due to consumer pop)
                if (!buf_valid[1] || (rd_en && buf_valid[0])) begin
                    fifo_rena     <= 1'b1;
                    fetch_pending <= 1'b1;
                end
            end
        end
    end : READ_BUFFER

endmodule : fifo_read_buffer
`default_nettype wire
