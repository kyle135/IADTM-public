//---------------------------------------------------------------------------------------
//  AHB 4-to-1 Arbiter (Simple Priority Encoder)
//  Purpose: Arbitrate between 4 AHB masters for shared slave access
//           Priority: Master 0 > Master 1 > Master 2 > Master 3
//---------------------------------------------------------------------------------------

`timescale 1 ps / 1 ps
`default_nettype none

module ahb_4_to_1_arbiter #(
    parameter ADDR_BITS = 32,
    parameter DATA_BITS = 32
) (
    input  wire clk,
    input  wire rstn,

    // Slave (shared resource)
    output wire                 s_HSEL,
    output wire [ADDR_BITS-1:0] s_HADDR,
    output wire                 s_HWRITE,
    output wire [2:0]           s_HSIZE,
    output wire [1:0]           s_HTRANS,
    output wire [3:0]           s_HPROT,
    output wire [DATA_BITS-1:0] s_HWDATA,
    input  wire [DATA_BITS-1:0] s_HRDATA,
    input  wire                 s_HREADY,

    // Master 0
    input  wire [ADDR_BITS-1:0] m0_HADDR,
    input  wire                 m0_HWRITE,
    input  wire [2:0]           m0_HSIZE,
    input  wire [1:0]           m0_HTRANS,
    input  wire [3:0]           m0_HPROT,
    input  wire [DATA_BITS-1:0] m0_HWDATA,
    output wire [DATA_BITS-1:0] m0_HRDATA,
    output wire                 m0_HREADY,

    // Master 1
    input  wire [ADDR_BITS-1:0] m1_HADDR,
    input  wire                 m1_HWRITE,
    input  wire [2:0]           m1_HSIZE,
    input  wire [1:0]           m1_HTRANS,
    input  wire [3:0]           m1_HPROT,
    input  wire [DATA_BITS-1:0] m1_HWDATA,
    output wire [DATA_BITS-1:0] m1_HRDATA,
    output wire                 m1_HREADY,

    // Master 2
    input  wire [ADDR_BITS-1:0] m2_HADDR,
    input  wire                 m2_HWRITE,
    input  wire [2:0]           m2_HSIZE,
    input  wire [1:0]           m2_HTRANS,
    input  wire [3:0]           m2_HPROT,
    input  wire [DATA_BITS-1:0] m2_HWDATA,
    output wire [DATA_BITS-1:0] m2_HRDATA,
    output wire                 m2_HREADY,

    // Master 3
    input  wire [ADDR_BITS-1:0] m3_HADDR,
    input  wire                 m3_HWRITE,
    input  wire [2:0]           m3_HSIZE,
    input  wire [1:0]           m3_HTRANS,
    input  wire [3:0]           m3_HPROT,
    input  wire [DATA_BITS-1:0] m3_HWDATA,
    output wire [DATA_BITS-1:0] m3_HRDATA,
    output wire                 m3_HREADY
);

    //-----------------------------------------------------------------------------------
    // Request and grant signals
    //-----------------------------------------------------------------------------------
    wire [3:0] request;  // m0_HTRANS[1] indicates valid request
    wire [1:0] grant;    // 2-bit grant signal (00=m0, 01=m1, 10=m2, 11=m3)

    assign request[0] = m0_HTRANS[1];
    assign request[1] = m1_HTRANS[1];
    assign request[2] = m2_HTRANS[1];
    assign request[3] = m3_HTRANS[1];

    //-----------------------------------------------------------------------------------
    // Priority Encoder (highest priority first)
    //-----------------------------------------------------------------------------------
    always_comb begin
        if      (request[0]) grant = 2'd0;  // m0 highest priority
        else if (request[1]) grant = 2'd1;  // m1 second
        else if (request[2]) grant = 2'd2;  // m2 third
        else                 grant = 2'd3;  // m3 lowest
    end

    //-----------------------------------------------------------------------------------
    // Address/Control Multiplexer (Slave side)
    //-----------------------------------------------------------------------------------
    always_comb begin
        case (grant)
            2'd0: begin
                s_HADDR  = m0_HADDR;
                s_HWRITE = m0_HWRITE;
                s_HSIZE  = m0_HSIZE;
                s_HTRANS = m0_HTRANS;
                s_HPROT  = m0_HPROT;
                s_HWDATA = m0_HWDATA;
            end
            2'd1: begin
                s_HADDR  = m1_HADDR;
                s_HWRITE = m1_HWRITE;
                s_HSIZE  = m1_HSIZE;
                s_HTRANS = m1_HTRANS;
                s_HPROT  = m1_HPROT;
                s_HWDATA = m1_HWDATA;
            end
            2'd2: begin
                s_HADDR  = m2_HADDR;
                s_HWRITE = m2_HWRITE;
                s_HSIZE  = m2_HSIZE;
                s_HTRANS = m2_HTRANS;
                s_HPROT  = m2_HPROT;
                s_HWDATA = m2_HWDATA;
            end
            default: begin  // 2'd3
                s_HADDR  = m3_HADDR;
                s_HWRITE = m3_HWRITE;
                s_HSIZE  = m3_HSIZE;
                s_HTRANS = m3_HTRANS;
                s_HPROT  = m3_HPROT;
                s_HWDATA = m3_HWDATA;
            end
        endcase
    end

    // Slave select: assert when any master requests access
    assign s_HSEL = |request;

    //-----------------------------------------------------------------------------------
    // Read Data and Ready Multiplexer (Master side)
    //-----------------------------------------------------------------------------------
    always_comb begin
        // Default: all masters see HREADY=0 (stalled)
        m0_HREADY = 1'b0;
        m1_HREADY = 1'b0;
        m2_HREADY = 1'b0;
        m3_HREADY = 1'b0;
        
        m0_HRDATA = {DATA_BITS{1'bx}};
        m1_HRDATA = {DATA_BITS{1'bx}};
        m2_HRDATA = {DATA_BITS{1'bx}};
        m3_HRDATA = {DATA_BITS{1'bx}};

        // Only the granted master gets ready and data
        case (grant)
            2'd0: begin
                m0_HREADY = s_HREADY;
                m0_HRDATA = s_HRDATA;
            end
            2'd1: begin
                m1_HREADY = s_HREADY;
                m1_HRDATA = s_HRDATA;
            end
            2'd2: begin
                m2_HREADY = s_HREADY;
                m2_HRDATA = s_HRDATA;
            end
            default: begin  // 2'd3
                m3_HREADY = s_HREADY;
                m3_HRDATA = s_HRDATA;
            end
        endcase
    end

endmodule : ahb_4_to_1_arbiter
`default_nettype wire
