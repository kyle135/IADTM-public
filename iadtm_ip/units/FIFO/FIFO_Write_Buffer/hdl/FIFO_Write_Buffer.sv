//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital To Me (IADTM)
//  Company:     It's All Digital To Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        FIFO_Write_Buffer.sv
//  Module:      FIFO_Write_Buffer
//  Description:
//      This module implements a buffer for the FIFO Write Interface to improve timing
//      and provide additional pipeline stages. It registers the write enable, write data,
//      and full signals to help with timing closure in high-speed designs.
//  Date:        2025-08-01
//---------------------------------------------------------------------------------------
`default_nettype none
module FIFO_Write_Buffer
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
    // Input FIFO Write Interface               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           in_fifo_wena,         // Input FIFO write enable
    input  wire [AXD-1:0] in_fifo_wdata,        // Input FIFO write data
    output reg            in_fifo_full,         // Output FIFO full signal (buffered)
    //------------------------------------------//---------------------------------------
    // Output FIFO Write Interface              // Descriptions
    //------------------------------------------//---------------------------------------
    output reg            out_fifo_wena,        // Output FIFO write enable (buffered)
    output reg  [AXD-1:0] out_fifo_wdata,       // Output FIFO write data (buffered)
    input  wire           out_fifo_full         // Input FIFO full signal from downstream
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer BUFFER_BITS = $clog2(BUFFER_DEPTH + 1);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic           wena;                   // Write enable
        logic [AXD-1:0] wdata;                  // Write data
    } fifo_write_t;

    //-----------------------------------------------------------------------------------
    // Local nets and registers
    //-----------------------------------------------------------------------------------
    fifo_write_t buffer_stages [0:BUFFER_DEPTH-1]; // Buffer stages
    reg [BUFFER_BITS-1:0] write_ptr;               // Write pointer
    reg [BUFFER_BITS-1:0] read_ptr;                // Read pointer
    reg [BUFFER_BITS-1:0] count;                   // Number of valid entries
    
    wire buffer_empty;                              // Buffer is empty
    wire buffer_full;                               // Buffer is full
    wire buffer_write_en;                           // Buffer write enable
    wire buffer_read_en;                            // Buffer read enable

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign buffer_empty = (count == 0);
    assign buffer_full  = (count == BUFFER_DEPTH);
    
    // Write to buffer when input is valid and buffer is not full
    assign buffer_write_en = in_fifo_wena && !buffer_full;
    
    // Read from buffer when buffer is not empty and downstream can accept data
    assign buffer_read_en = !buffer_empty && !out_fifo_full;
    
    // Backpressure: signal full when buffer is full
    always @(*) begin
        in_fifo_full = buffer_full || out_fifo_full;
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
            buffer_stages[write_ptr].wena  <= in_fifo_wena;
            buffer_stages[write_ptr].wdata <= in_fifo_wdata;
        end
    end

    //-----------------------------------------------------------------------------------
    // Output assignment
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            out_fifo_wena  <= 1'b0;
            out_fifo_wdata <= {AXD{1'b0}};
        end else if (buffer_read_en) begin
            out_fifo_wena  <= buffer_stages[read_ptr].wena;
            out_fifo_wdata <= buffer_stages[read_ptr].wdata;
        end else if (!buffer_empty) begin
            // Keep output valid when buffer has data but downstream is not ready
            out_fifo_wena  <= buffer_stages[read_ptr].wena;
            out_fifo_wdata <= buffer_stages[read_ptr].wdata;
        end else begin
            // Clear output when buffer is empty
            out_fifo_wena  <= 1'b0;
            out_fifo_wdata <= {AXD{1'b0}};
        end
    end

endmodule : FIFO_Write_Buffer
`default_nettype wire
