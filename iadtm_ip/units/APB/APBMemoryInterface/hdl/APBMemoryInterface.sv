//---------------------------------------------------------------------------------------
// File        : APBSlaveMemory.sv
// Author      : Kyle D. Gilsdorf
// Company     : It's All Digital To Me
// License     : Creative Commons Attribution 4.0 International (c) 2018
// Description :

//---------------------------------------------------------------------------------------
`default_nettype none
module APBMemoryInterface
#(  //----------------------------------//-----------------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-----------------------------------------------
    parameter integer     D = 32,       // Width of Data bus in bits.
    parameter integer     N = 1024,     // Depth of memory
    parameter integer     A = $clog2(N),// Width of Address bus in bits.
    parameter integer     B = 4,        // Number of byte lanes.
    parameter integer     O = 4,        // Width of Slave Select bus in bits.
    parameter bit [O-1:0] I = 1,        // ID of Slave for select line.
    parameter string      MEMINIT_FILE = "" // Memory initialization file for SimpleMemory
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Description(s)
    //----------------------------------//-----------------------------------------------
    input  wire         pclk,           // Clock
    input  wire         presetn,        // Reset (Active LOW)
    //----------------------------------//-----------------------------------------------
    // Interface Signals                // Description(s)
    //----------------------------------//-----------------------------------------------
    input  wire [A-1:0] paddr,          // Address
    input  wire [  2:0] pprot,          // Protection type
    input  wire [O-1:0] pselx,          // Select
    input  wire         penable,        // Enable
    input  wire         pwrite,         // Direction
    input  wire [D-1:0] pwdata,         // Write data
    input  wire [B-1:0] pstrb,          // Write strobes
    output reg          pready,         // Ready
    output wire [D-1:0] prdata,         // Read Data
    output reg          pslverr,        // Transfer failure
    //----------------------------------//-----------------------------------------------
    // Memory Interface Signals        // Description(s)
    //----------------------------------//-----------------------------------------------
    output wire         mem_wena,       // Memory Write Enable
    output wire [A-1:0] mem_addr,       // Memory Address
    output wire [D-1:0] mem_wdat,       // Memory Write Data
    output wire         mem_rena,       // Memory Read Enable
    input  wire [D-1:0] mem_rdat        // Memory Read Data
);

    import APB_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters and typedefs
    //-------------------------------------------------------------------------
    typedef enum reg [1:0] {
        APB_IDLE  = 'd0,
        APB_READ  = 'd1,
        APB_WRITE = 'd2,
        APB_ERROR = 'd3
    } apb_slave_state_t;

    //-------------------------------------------------------------------------
    // Local net declaration
    //-------------------------------------------------------------------------
    wire pwren;
    wire prden;
    wire [D/B-1:0] pwdata_strb_byte_0;
    wire [D/B-1:0] pwdata_strb_byte_1;
    wire [D/B-1:0] pwdata_strb_byte_2;
    wire [D/B-1:0] pwdata_strb_byte_3;
    apb_slave_state_t apb_slave_state;

    //-------------------------------------------------------------------------
    // Combinational and Continuous Logic
    //-------------------------------------------------------------------------
    assign prdata   = mem_rdat;
    assign mem_addr = paddr;
    assign mem_wena =  pwrite & penable & pready;
    assign mem_rena = ~pwrite & penable & pready;
    assign pwdata_strb_byte_0 = pstrb[0] ? pwdata[ 7: 0] : prdata[ 7: 0];
    assign pwdata_strb_byte_1 = pstrb[1] ? pwdata[15: 8] : prdata[15: 8];
    assign pwdata_strb_byte_2 = pstrb[2] ? pwdata[23:16] : prdata[23:16];
    assign pwdata_strb_byte_3 = pstrb[3] ? pwdata[31:24] : prdata[31:24];
    assign mem_wdat = {pwdata_strb_byte_3, pwdata_strb_byte_2,
                          pwdata_strb_byte_1, pwdata_strb_byte_0};
    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------
    always@(posedge pclk, negedge presetn) begin
        if (~presetn) begin
            pready          <= apb_ready_t'(APB_READY);
            pslverr         <= apb_error_t'(APB_NO_ERROR);
            apb_slave_state <= APB_IDLE;
        end
        else begin

        end
    end

    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------

endmodule : APBMemoryInterface
`default_nettype wire
