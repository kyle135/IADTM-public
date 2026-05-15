//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_i2c.sv
//  Module:      axim_i2c
//  Description:
//      AXI4-Lite slave register-mapped I2C master. Exposes six 32-bit
//      registers controlling an embedded I2C-master FSM (axim_i2c_master):
//      DEV_ADDR, WDATA, RDATA, CTRL (start), STATUS (busy + ACK flags),
//      and IRQ (sticky idle-edge interrupt with software-clearable pending
//      bit and a separate enable).
//
//      Software writes DEV_ADDR/WDATA (and bit 7 of CTRL for read-vs-write),
//      writes CTRL[0]=1 to launch a single-byte I2C transaction, polls
//      STATUS[0] (busy) or services o_irq, then reads RDATA (for reads) and
//      STATUS[2:1] (address/data ACK flags).
//
//      AXI writes capture AW and W independently and commit when both have
//      arrived; reads return the addressed register the cycle after the AR
//      handshake. Unmapped offsets return AXI_RESP_SLVERR.
//
//      The wrapper presents SDA as `inout io_sda` and translates between
//      the master's `o_sda_oen` / `i_sda_in` open-drain pair and the
//      bidirectional bus via an internal tri-state assign.
//
//  Date:        2026-05-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_i2c
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int A       = 32,                 // AXI address width in bits
    parameter int D       = 32,                 // AXI data    width in bits
    parameter int SCL_DIV = 4                   // AXI clocks per SCL half-period
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rstn,               // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Address Channel          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_awvalid,      // Write address valid
    output reg            o_s_axi_awready,      // Write address ready
    input  wire [  A-1:0] i_s_axi_awaddr,       // Write address
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Data Channel             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_wvalid,       // Write data valid
    output reg            o_s_axi_wready,       // Write data ready
    input  wire [  D-1:0] i_s_axi_wdata,        // Write data
    input  wire [D/8-1:0] i_s_axi_wstrb,        // Write byte strobes
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Response Channel         // Descriptions
    //------------------------------------------//---------------------------------------
    output reg            o_s_axi_bvalid,       // Write response valid
    input  wire           i_s_axi_bready,       // Write response ready
    output reg  [    1:0] o_s_axi_bresp,        // Write response (00=OKAY)
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Read Address Channel           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_arvalid,      // Read address valid
    output reg            o_s_axi_arready,      // Read address ready
    input  wire [  A-1:0] i_s_axi_araddr,       // Read address
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Read Data Channel              // Descriptions
    //------------------------------------------//---------------------------------------
    output reg            o_s_axi_rvalid,       // Read data valid
    input  wire           i_s_axi_rready,       // Read data ready
    output reg  [  D-1:0] o_s_axi_rdata,        // Read data
    output reg  [    1:0] o_s_axi_rresp,        // Read response (00=OKAY)
    //------------------------------------------//---------------------------------------
    // I2C Bus                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_scl,                // I2C clock (push-pull; idles high)
    inout  wire           io_sda,               // I2C data  (open-drain; external pull-up)
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_irq                 // Level-sensitive IRQ (pending & enable)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Register-map addresses (full A-bit compare -- no aliasing)
    localparam logic [A-1:0] ADDR_DEV_ADDR = 'h00; // DEV_ADDR (R/W, [6:0])
    localparam logic [A-1:0] ADDR_WDATA    = 'h04; // WDATA    (R/W, [7:0])
    localparam logic [A-1:0] ADDR_RDATA    = 'h08; // RDATA    (RO,  [7:0])
    localparam logic [A-1:0] ADDR_CTRL     = 'h0C; // CTRL: bit0=start (W1S, self-clear); bit1=rw
    localparam logic [A-1:0] ADDR_STATUS   = 'h10; // STATUS: [0]=busy, [1]=addr_ack, [2]=data_ack
    localparam logic [A-1:0] ADDR_IRQ      = 'h14; // IRQ: [0]=pending (W1C), [1]=enable (R/W)

    // AXI4-Lite response codes
    localparam logic [1:0]   AXI_RESP_OKAY   = 2'b00;
    localparam logic [1:0]   AXI_RESP_SLVERR = 2'b10;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Register file
    reg  [6:0]   r_dev_addr;        // DEV_ADDR
    reg  [7:0]   r_wdata;           // WDATA
    reg          r_rw;              // CTRL[1] (0=write, 1=read)
    reg          r_start_request;   // Latched start request
    reg          r_irq_enable;      // IRQ[1]
    reg          r_irq_pending;     // IRQ[0] (sticky; set busy->idle, W1C)
    reg          r_busy_prev;       // For busy -> idle edge detect

    // AXI write capture
    reg          r_aw_done;
    reg          r_w_done;
    reg  [A-1:0] r_waddr;
    reg  [D-1:0] r_wdata_axi;
    reg  [D/8-1:0] r_wstrb;

    // Master interconnect
    wire         w_i2c_done;
    wire [7:0]   w_i2c_rdata;
    wire         w_i2c_addr_ack;
    wire         w_i2c_data_ack;
    wire         w_i2c_start;
    wire         w_sda_oen;
    wire         w_sda_in;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Drive a one-cycle start pulse: request is latched on CTRL[0]=1 and gated by
    // master `done`, so the pulse only fires while the master is in I2C_IDLE.
    assign w_i2c_start = r_start_request & w_i2c_done;

    // IRQ output: gated pending bit.
    assign o_irq = r_irq_pending & r_irq_enable;

    // SDA open-drain glue: master pulls low via oen=0; otherwise SDA floats and
    // the external pull-up returns the bus high. `w_sda_in` is the value the bus
    // actually settles to, which the master uses for ACK / read-data capture.
    assign io_sda  = w_sda_oen ? 1'bz : 1'b0;
    assign w_sda_in = io_sda;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Write path - latch AW and W independently, commit when both received.
    // Also handles start-request consumption and IRQ busy->idle edge set.
    always_ff @(posedge i_clk, negedge i_rstn) begin : WRITE_PATH
        if (!i_rstn) begin
            o_s_axi_awready <= 1'b1;
            o_s_axi_wready  <= 1'b1;
            o_s_axi_bvalid  <= 1'b0;
            o_s_axi_bresp   <= AXI_RESP_OKAY;
            r_aw_done       <= 1'b0;
            r_w_done        <= 1'b0;
            r_waddr         <= '0;
            r_wdata_axi     <= '0;
            r_wstrb         <= '0;
            r_dev_addr      <= 7'd0;
            r_wdata         <= 8'd0;
            r_rw            <= 1'b0;
            r_start_request <= 1'b0;
            r_irq_enable    <= 1'b0;
            r_irq_pending   <= 1'b0;
            r_busy_prev     <= 1'b0;
        end
        else begin
            // Clear the start request as soon as the master leaves IDLE
            if (r_start_request && !w_i2c_done)
                r_start_request <= 1'b0;

            // Accept write address
            if (i_s_axi_awvalid && o_s_axi_awready) begin
                r_waddr         <= i_s_axi_awaddr;
                o_s_axi_awready <= 1'b0;
                r_aw_done       <= 1'b1;
            end
            // Accept write data
            if (i_s_axi_wvalid && o_s_axi_wready) begin
                r_wdata_axi    <= i_s_axi_wdata;
                r_wstrb        <= i_s_axi_wstrb;
                o_s_axi_wready <= 1'b0;
                r_w_done       <= 1'b1;
            end
            // Commit write
            if (r_aw_done && r_w_done) begin
                o_s_axi_bresp <= AXI_RESP_OKAY;
                case (r_waddr)
                    ADDR_DEV_ADDR: begin
                        if (r_wstrb[0]) r_dev_addr <= r_wdata_axi[6:0];
                    end
                    ADDR_WDATA: begin
                        if (r_wstrb[0]) r_wdata <= r_wdata_axi[7:0];
                    end
                    ADDR_CTRL: begin
                        if (r_wstrb[0]) begin
                            // bit 0 = start (W1S, self-clear)
                            if (r_wdata_axi[0]) r_start_request <= 1'b1;
                            // bit 1 = direction (0=write, 1=read), sticky R/W
                            r_rw <= r_wdata_axi[1];
                        end
                    end
                    ADDR_IRQ: begin
                        if (r_wstrb[0]) begin
                            if (r_wdata_axi[0]) r_irq_pending <= 1'b0;  // W1C
                            r_irq_enable <= r_wdata_axi[1];
                        end
                    end
                    ADDR_RDATA,
                    ADDR_STATUS:
                        ; // RO: data dropped, mapped -> OKAY
                    default:
                        o_s_axi_bresp <= AXI_RESP_SLVERR; // Unmapped offset
                endcase
                o_s_axi_bvalid  <= 1'b1;
                r_aw_done       <= 1'b0;
                r_w_done        <= 1'b0;
                o_s_axi_awready <= 1'b1;
                o_s_axi_wready  <= 1'b1;
            end
            // Clear bvalid when master accepts the response
            if (o_s_axi_bvalid && i_s_axi_bready)
                o_s_axi_bvalid <= 1'b0;

            // IRQ set on busy -> idle. Written AFTER the W1C clear above so a
            // simultaneous SW clear + HW set leaves pending=1 (set-wins).
            r_busy_prev <= ~w_i2c_done;
            if (r_busy_prev && w_i2c_done)
                r_irq_pending <= 1'b1;
        end
    end : WRITE_PATH

    // Read path - single-cycle response
    always_ff @(posedge i_clk, negedge i_rstn) begin : READ_PATH
        if (!i_rstn) begin
            o_s_axi_arready <= 1'b1;
            o_s_axi_rvalid  <= 1'b0;
            o_s_axi_rdata   <= '0;
            o_s_axi_rresp   <= AXI_RESP_OKAY;
        end
        else begin
            if (i_s_axi_arvalid && o_s_axi_arready) begin
                o_s_axi_arready <= 1'b0;
                o_s_axi_rvalid  <= 1'b1;
                case (i_s_axi_araddr)
                    ADDR_DEV_ADDR: begin
                        o_s_axi_rdata <= {{(D-7){1'b0}}, r_dev_addr};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_WDATA: begin
                        o_s_axi_rdata <= {{(D-8){1'b0}}, r_wdata};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_RDATA: begin
                        o_s_axi_rdata <= {{(D-8){1'b0}}, w_i2c_rdata};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_CTRL: begin
                        // Start is self-clearing; report direction in bit 1
                        o_s_axi_rdata <= {{(D-2){1'b0}}, r_rw, 1'b0};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_STATUS: begin
                        o_s_axi_rdata <= {{(D-3){1'b0}},
                                          w_i2c_data_ack,
                                          w_i2c_addr_ack,
                                          ~w_i2c_done};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_IRQ: begin
                        o_s_axi_rdata <= {{(D-2){1'b0}}, r_irq_enable, r_irq_pending};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    default: begin
                        o_s_axi_rdata <= '0;
                        o_s_axi_rresp <= AXI_RESP_SLVERR; // Unmapped offset
                    end
                endcase
            end
            if (o_s_axi_rvalid && i_s_axi_rready) begin
                o_s_axi_rvalid  <= 1'b0;
                o_s_axi_arready <= 1'b1;
            end
        end
    end : READ_PATH

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    axim_i2c_master
    #(  .SCL_DIV ( SCL_DIV ))
    u_master
    (   .i_clk           ( i_clk          ),
        .i_rstn          ( i_rstn         ),
        .i_i2c_start     ( w_i2c_start    ),
        .o_i2c_done      ( w_i2c_done     ),
        .i_i2c_dev_addr  ( r_dev_addr     ),
        .i_i2c_rw        ( r_rw           ),
        .i_i2c_wdata     ( r_wdata        ),
        .o_i2c_rdata     ( w_i2c_rdata    ),
        .o_i2c_addr_ack  ( w_i2c_addr_ack ),
        .o_i2c_data_ack  ( w_i2c_data_ack ),
        .o_scl           ( o_scl          ),
        .o_sda_oen       ( w_sda_oen      ),
        .i_sda_in        ( w_sda_in       ));

endmodule : axim_i2c
`default_nettype wire
