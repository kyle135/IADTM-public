// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  AHB 4-to-1 Arbiter
//  Purpose: Arbitrate between 4 AHB masters for shared slave access
//           using held round-robin grants.
//---------------------------------------------------------------------------------------

`timescale 1 ps / 1 ps
`default_nettype none

module ahb_4_to_1_arbiter #(
    parameter ADDR_BITS = 32,
    parameter DATA_BITS = 32
) (
    input  wire clk,
    input  wire rst_n,

    // Slave (shared resource)
    output wire                 s_HSEL,
    output logic [ADDR_BITS-1:0] s_HADDR,
    output logic                 s_HWRITE,
    output logic [2:0]           s_HSIZE,
    output logic [1:0]           s_HTRANS,
    output logic [3:0]           s_HPROT,
    output logic [DATA_BITS-1:0] s_HWDATA,
    input  wire [DATA_BITS-1:0] s_HRDATA,
    input  wire                 s_HREADY,
    output logic [1:0]           s_master,   // Master whose address phase is on s_* (snoop source)

    // Master 0
    input  wire [ADDR_BITS-1:0] m0_HADDR,
    input  wire                 m0_HWRITE,
    input  wire [2:0]           m0_HSIZE,
    input  wire [1:0]           m0_HTRANS,
    input  wire [3:0]           m0_HPROT,
    input  wire [DATA_BITS-1:0] m0_HWDATA,
    output logic [DATA_BITS-1:0] m0_HRDATA,
    output logic                 m0_HREADY,

    // Master 1
    input  wire [ADDR_BITS-1:0] m1_HADDR,
    input  wire                 m1_HWRITE,
    input  wire [2:0]           m1_HSIZE,
    input  wire [1:0]           m1_HTRANS,
    input  wire [3:0]           m1_HPROT,
    input  wire [DATA_BITS-1:0] m1_HWDATA,
    output logic [DATA_BITS-1:0] m1_HRDATA,
    output logic                 m1_HREADY,

    // Master 2
    input  wire [ADDR_BITS-1:0] m2_HADDR,
    input  wire                 m2_HWRITE,
    input  wire [2:0]           m2_HSIZE,
    input  wire [1:0]           m2_HTRANS,
    input  wire [3:0]           m2_HPROT,
    input  wire [DATA_BITS-1:0] m2_HWDATA,
    output logic [DATA_BITS-1:0] m2_HRDATA,
    output logic                 m2_HREADY,

    // Master 3
    input  wire [ADDR_BITS-1:0] m3_HADDR,
    input  wire                 m3_HWRITE,
    input  wire [2:0]           m3_HSIZE,
    input  wire [1:0]           m3_HTRANS,
    input  wire [3:0]           m3_HPROT,
    input  wire [DATA_BITS-1:0] m3_HWDATA,
    output logic [DATA_BITS-1:0] m3_HRDATA,
    output logic                 m3_HREADY
);

    //-----------------------------------------------------------------------------------
    // Request and grant signals
    //-----------------------------------------------------------------------------------
    wire [3:0] request;  // m0_HTRANS[1] indicates valid request
    logic [1:0] grant;
    logic [1:0] last_grant;
    logic [1:0] data_owner;
    logic       active;
    logic       data_valid;

    assign request[0] = m0_HTRANS[1];
    assign request[1] = m1_HTRANS[1];
    assign request[2] = m2_HTRANS[1];
    assign request[3] = m3_HTRANS[1];

    function automatic logic [1:0] next_grant(
        input logic [3:0] req,
        input logic [1:0] last
    );
        logic [1:0] candidate;
        logic found;
        integer offset;
    begin
        next_grant = last;
        found = 1'b0;
        for (offset = 1; offset <= 4; offset++) begin
            candidate = last + offset[1:0];
            if (!found && req[candidate]) begin
                next_grant = candidate;
                found = 1'b1;
            end
        end
    end
    endfunction

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            grant      <= 2'd0;
            last_grant <= 2'd3;
            data_owner <= 2'd0;
            active     <= 1'b0;
            data_valid <= 1'b0;
        end else if (!active || s_HREADY) begin
            if (s_HREADY) begin
                if (s_HSEL && s_HTRANS[1]) begin
                    data_owner <= grant;
                    data_valid <= 1'b1;
                end else begin
                    data_valid <= 1'b0;
                end
            end

            if (|request) begin
                if (active)
                    last_grant <= grant;
                grant  <= next_grant(request, active ? grant : last_grant);
                active <= 1'b1;
            end else begin
                if (active)
                    last_grant <= grant;
                active <= 1'b0;
            end
        end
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
            end
            2'd1: begin
                s_HADDR  = m1_HADDR;
                s_HWRITE = m1_HWRITE;
                s_HSIZE  = m1_HSIZE;
                s_HTRANS = m1_HTRANS;
                s_HPROT  = m1_HPROT;
            end
            2'd2: begin
                s_HADDR  = m2_HADDR;
                s_HWRITE = m2_HWRITE;
                s_HSIZE  = m2_HSIZE;
                s_HTRANS = m2_HTRANS;
                s_HPROT  = m2_HPROT;
            end
            default: begin  // 2'd3
                s_HADDR  = m3_HADDR;
                s_HWRITE = m3_HWRITE;
                s_HSIZE  = m3_HSIZE;
                s_HTRANS = m3_HTRANS;
                s_HPROT  = m3_HPROT;
            end
        endcase
    end

    // Write data belongs to the data phase, whose owner can differ from the next grant.
    always_comb begin
        case (data_owner)
            2'd0:    s_HWDATA = m0_HWDATA;
            2'd1:    s_HWDATA = m1_HWDATA;
            2'd2:    s_HWDATA = m2_HWDATA;
            default: s_HWDATA = m3_HWDATA;
        endcase
    end

    assign s_master = grant;

    // Slave select: assert when any master requests access
    assign s_HSEL = active && request[grant];

    //-----------------------------------------------------------------------------------
    // Read Data and Ready Multiplexer (Master side)
    //-----------------------------------------------------------------------------------
    always_comb begin
        m0_HREADY = 1'b0;
        m1_HREADY = 1'b0;
        m2_HREADY = 1'b0;
        m3_HREADY = 1'b0;

        m0_HRDATA = {DATA_BITS{1'b0}};
        m1_HRDATA = {DATA_BITS{1'b0}};
        m2_HRDATA = {DATA_BITS{1'b0}};
        m3_HRDATA = {DATA_BITS{1'b0}};

        // The current grant accepts address phases; data responses go to their
        // recorded owner, which may differ when address and data phases overlap.
        if (active && request[grant]) case (grant)
            2'd0: begin
                m0_HREADY = s_HREADY;
            end
            2'd1: begin
                m1_HREADY = s_HREADY;
            end
            2'd2: begin
                m2_HREADY = s_HREADY;
            end
            default: begin  // 2'd3
                m3_HREADY = s_HREADY;
            end
        endcase

        if (data_valid) case (data_owner)
            2'd0: begin
                m0_HREADY = s_HREADY;
                m0_HRDATA = s_HREADY ? s_HRDATA : {DATA_BITS{1'b0}};
            end
            2'd1: begin
                m1_HREADY = s_HREADY;
                m1_HRDATA = s_HREADY ? s_HRDATA : {DATA_BITS{1'b0}};
            end
            2'd2: begin
                m2_HREADY = s_HREADY;
                m2_HRDATA = s_HREADY ? s_HRDATA : {DATA_BITS{1'b0}};
            end
            default: begin
                m3_HREADY = s_HREADY;
                m3_HRDATA = s_HREADY ? s_HRDATA : {DATA_BITS{1'b0}};
            end
        endcase
    end

endmodule : ahb_4_to_1_arbiter
`default_nettype wire
