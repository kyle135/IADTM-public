//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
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
#(  //--------------------------------------//------------------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//------------------------------------------
    parameter int AW      = 4,              // Address width — 2**AW word registers
    parameter int DW      = 32,             // Data width in bits
    parameter int LATENCY = 1               // Fixed read latency (1 or 2)
)  (//--------------------------------------//------------------------------------------
    // Global Signals                       // Description(s)
    //--------------------------------------//------------------------------------------
    input  wire           clk,              // Clock
    input  wire           reset,            // Synchronous reset (active high)
    //--------------------------------------//------------------------------------------
    // Avalon-MM Slave                      // Description(s)
    //--------------------------------------//------------------------------------------
    input  wire [AW-1:0]  address,          // Byte address (word-aligned expected)
    input  wire           read,             // Read request
    input  wire           write,            // Write request
    input  wire [DW-1:0]  writedata,        // Write data
    input  wire [DW/8-1:0] byteenable,      // Byte enables (write only)
    output reg  [DW-1:0]  readdata,         // Read data (valid LATENCY cycles after read)
    output reg            readdatavalid,    // Read data valid qualifier
    output wire           waitrequest       // Back-pressure (0 = always ready)
);

    //-----------------------------------------------------------------------------------
    // Internal register file: 2**AW locations of DW-bit words
    //-----------------------------------------------------------------------------------
    localparam int NREGS = 1 << AW;

    reg [DW-1:0] regs [0:NREGS-1];

    //-----------------------------------------------------------------------------------
    // waitrequest: this slave is always ready
    //-----------------------------------------------------------------------------------
    assign waitrequest = 1'b0;

    //-----------------------------------------------------------------------------------
    // Write port
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk) begin : WRITE_PORT
        if (reset) begin
            for (int i = 0; i < NREGS; i++) regs[i] <= '0;
        end else if (write) begin
            for (int b = 0; b < DW/8; b++) begin
                if (byteenable[b])
                    regs[address][b*8 +: 8] <= writedata[b*8 +: 8];
            end
        end
    end : WRITE_PORT

    //-----------------------------------------------------------------------------------
    // Read port (fixed latency = LATENCY cycles)
    // LATENCY == 1: register address once; LATENCY == 2: two-stage pipeline
    //-----------------------------------------------------------------------------------
    generate
        if (LATENCY == 1) begin : GEN_LAT1
            always_ff @(posedge clk) begin
                readdatavalid <= 1'b0;
                if (reset) begin
                    readdata      <= '0;
                    readdatavalid <= 1'b0;
                end else if (read) begin
                    readdata      <= regs[address];
                    readdatavalid <= 1'b1;
                end
            end
        end else begin : GEN_LAT2
            reg            rd_pipe;
            reg [DW-1:0]   rd_data_pipe;
            always_ff @(posedge clk) begin
                if (reset) begin
                    rd_pipe       <= 1'b0;
                    rd_data_pipe  <= '0;
                    readdata      <= '0;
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
