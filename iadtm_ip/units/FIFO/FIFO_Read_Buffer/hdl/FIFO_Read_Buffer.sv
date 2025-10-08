//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital To Me (IADTM)
//  Company:     It's All Digital To Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        FIFO_Read_Buffer.sv
//  Module:      FIFO_Read_Buffer
//  Description:
//      This module implements a buffer for the FIFO Read Interface to improve timing
//      and provide additional pipeline stages. It registers the read enable, read data,
//      and empty signals to help with timing closure in high-speed designs.
//  Date:        2025-08-01
//---------------------------------------------------------------------------------------
`default_nettype none
module FIFO_Read_Buffer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      AXD = 64,            // Data bus width in bits
    parameter integer      BUFFER_DEPTH = 2     // Buffer depth (1 = single stage, 2 = double stage, etc.)
)  (//------------------------------------------//---------------------------------------
    // Clock and Reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           clk,                  // Clock signal
    input  wire           rstn,                 // Reset signal (active-low)
    //------------------------------------------//---------------------------------------
    // Input FIFO Read Interface                // Descriptions
    //------------------------------------------//---------------------------------------
    output reg            in_fifo_rena,         // Output FIFO read enable (to upstream FIFO)
    input  wire [AXD-1:0] in_fifo_rdata,        // Input FIFO read data (from upstream FIFO)
    input  wire           in_fifo_empty,        // Input FIFO empty signal (from upstream FIFO)
    //------------------------------------------//---------------------------------------
    // Output FIFO Read Interface               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           out_fifo_rena,        // Input FIFO read enable (from downstream)
    output reg  [AXD-1:0] out_fifo_rdata,       // Output FIFO read data (buffered)
    output reg            out_fifo_empty        // Output FIFO empty signal (buffered)
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer BUFFER_BITS = $clog2(BUFFER_DEPTH + 1);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic [AXD-1:0] rdata;                  // Read data
        logic           valid;                  // Data valid flag
    } fifo_read_t;

    //-----------------------------------------------------------------------------------
    // Local nets and registers
    //-----------------------------------------------------------------------------------
    fifo_read_t buffer_stages [0:BUFFER_DEPTH-1]; // Buffer stages
    reg [BUFFER_BITS-1:0] write_ptr;               // Write pointer
    reg [BUFFER_BITS-1:0] read_ptr;                // Read pointer
    reg [BUFFER_BITS-1:0] count;                   // Number of valid entries
    
    wire buffer_empty;                              // Buffer is empty
    wire buffer_full;                               // Buffer is full
    wire buffer_write_en;                           // Buffer write enable
    wire buffer_read_en;                            // Buffer read enable
    wire upstream_read_en;                          // Read enable to upstream FIFO

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign buffer_empty = (count == 0);
    assign buffer_full  = (count == BUFFER_DEPTH);
    
    // Read from upstream FIFO when buffer is not full and upstream has data
    assign upstream_read_en = !buffer_full && !in_fifo_empty;
    assign buffer_write_en = upstream_read_en;
    
    // Read from buffer when downstream requests and buffer has data
    assign buffer_read_en = out_fifo_rena && !buffer_empty;
    
    // Output empty when buffer is empty
    always @(*) begin
        out_fifo_empty = buffer_empty;
    end

    // Generate read enable to upstream FIFO
    always @(*) begin
        in_fifo_rena = upstream_read_en;
    end

    //-----------------------------------------------------------------------------------
    // Buffer management logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            write_ptr <= 0;
            read_ptr  <= 0;
            count     <= 0;
        end else begin
            // Handle simultaneous read and write
            case ({buffer_write_en, buffer_read_en})
                2'b00: begin
                    // No operation
                end
                2'b01: begin
                    // Read only
                    if (!buffer_empty) begin
                        read_ptr <= (read_ptr + 1) % BUFFER_DEPTH;
                        count <= count - 1;
                    end
                end
                2'b10: begin
                    // Write only
                    if (!buffer_full) begin
                        write_ptr <= (write_ptr + 1) % BUFFER_DEPTH;
                        count <= count + 1;
                    end
                end
                2'b11: begin
                    // Simultaneous read and write
                    if (!buffer_empty && !buffer_full) begin
                        write_ptr <= (write_ptr + 1) % BUFFER_DEPTH;
                        read_ptr  <= (read_ptr + 1) % BUFFER_DEPTH;
                        // count remains the same
                    end else if (!buffer_full) begin
                        // Only write (buffer was empty)
                        write_ptr <= (write_ptr + 1) % BUFFER_DEPTH;
                        count <= count + 1;
                    end else if (!buffer_empty) begin
                        // Only read (buffer was full)
                        read_ptr <= (read_ptr + 1) % BUFFER_DEPTH;
                        count <= count - 1;
                    end
                end
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Buffer data storage
    //-----------------------------------------------------------------------------------
    always @(posedge clk) begin
        if (buffer_write_en) begin
            buffer_stages[write_ptr].rdata <= in_fifo_rdata;
            buffer_stages[write_ptr].valid <= 1'b1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Output assignment
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            out_fifo_rdata <= {AXD{1'b0}};
        end else if (!buffer_empty) begin
            // Output data from buffer when available
            out_fifo_rdata <= buffer_stages[read_ptr].rdata;
        end else begin
            // Keep last valid data when buffer is empty
            // This helps maintain stable outputs
        end
    end

    //-----------------------------------------------------------------------------------
    // Optional: Buffer status monitoring (for debug)
    //-----------------------------------------------------------------------------------
    `ifdef DEBUG_FIFO_READ_BUFFER
    always @(posedge clk) begin
        if (buffer_write_en && buffer_read_en) begin
            $display("[%t] FIFO_Read_Buffer: Simultaneous R/W, count=%0d", $time, count);
        end else if (buffer_write_en) begin
            $display("[%t] FIFO_Read_Buffer: Write data=0x%h, count=%0d", $time, in_fifo_rdata, count+1);
        end else if (buffer_read_en) begin
            $display("[%t] FIFO_Read_Buffer: Read data=0x%h, count=%0d", $time, buffer_stages[read_ptr].rdata, count-1);
        end
        
        if (buffer_full) begin
            $display("[%t] FIFO_Read_Buffer: Buffer FULL", $time);
        end
        if (buffer_empty) begin
            $display("[%t] FIFO_Read_Buffer: Buffer EMPTY", $time);
        end
    end
    `endif

endmodule : FIFO_Read_Buffer
`default_nettype wire