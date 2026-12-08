//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_spi.sv
//  Module:      axim_spi
//  Description:
//      AXI4-Lite slave register-mapped SPI master. Exposes nine 32-bit
//      registers controlling an embedded SPI-master FSM (spi_master):
//      CMD, ADR, WDATA, RDATA, CTRL (start), STATUS (busy), CS_SEL
//      (multi-slave chip-select index), PHASE_EN (address/data phase
//      enables for command-only and command+address-only transactions),
//      and IRQ (sticky idle-edge interrupt with software-clearable
//      pending bit and a separate enable).
//
//      Software writes CMD/ADR/WDATA, configures CS_SEL/PHASE_EN as
//      needed, writes CTRL[0]=1 to launch a transaction, then either
//      polls STATUS[0] or services an `o_irq` rising edge. RDATA is
//      read after IDLE for read transactions.
//
//      The write datapath captures the AW and W channels independently
//      and commits the access once both have been received; the read
//      datapath returns data the cycle after the AR handshake. Unmapped
//      offsets return AXI_RESP_SLVERR on read and write, as does a CS_SEL
//      write whose value is not a valid chip-select index (>= NUM_CS).
//
//      Clock polarity (CPOL) and phase (CPHA) are compile-time
//      parameters on the embedded master; the wrapper itself is
//      mode-agnostic.
//
//  Date:        2026-05-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_spi
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int AXI_CLK_IN_MHZ = 200,          // AXI clock frequency in MHz
    parameter int SPI_CLK_IN_MHZ =  10,          // Target SPI clock frequency in MHz
    parameter int SC             =   8,          // SPI command field width in bits
    parameter int SA             =   8,          // SPI address field width in bits
    parameter int SD             =  32,          // SPI data    field width in bits
    parameter int A              =  32,          // AXI address width in bits
    parameter int D              =  32,          // AXI data    width in bits
    parameter int CPOL           =   0,          // SCLK idle polarity (0 = idle low)
    parameter int CPHA           =   0,          // Shift edge selector (0 = trailing, 1 = leading)
    parameter int NUM_CS         =   1,          // Number of chip-select lines
    parameter int CSW            = (NUM_CS > 1) ? $clog2(NUM_CS) : 1 // CS-select width
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,               // Active-low asynchronous reset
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
    // SPI Bus                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [NUM_CS-1:0] o_spi_cs,          // SPI chip-select vector (active-low)
    output wire           o_spi_sclk,           // SPI serial clock
    output wire           o_spi_mosi,           // Master out, slave in
    input  wire           i_spi_miso,           // Master in,  slave out
    output wire           o_spi_dir,            // 3-wire direction (1=output, 0=input)
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_irq                 // Level-sensitive IRQ (pending & enable)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Register-map addresses (full A-bit compare — no aliasing across the address space)
    localparam logic [A-1:0] ADDR_CMD      = 'h00; // SPI command   byte    (R/W)
    localparam logic [A-1:0] ADDR_ADR      = 'h04; // SPI address   byte    (R/W)
    localparam logic [A-1:0] ADDR_WDATA    = 'h08; // SPI write data        (R/W)
    localparam logic [A-1:0] ADDR_RDATA    = 'h0C; // SPI read  data        (RO)
    localparam logic [A-1:0] ADDR_CTRL     = 'h10; // Control: bit0=start (W1S, self-clear)
    localparam logic [A-1:0] ADDR_STATUS   = 'h14; // Status:  bit0=busy  (RO)
    localparam logic [A-1:0] ADDR_CS_SEL   = 'h18; // CS index (R/W, [CSW-1:0])
    localparam logic [A-1:0] ADDR_PHASE_EN = 'h1C; // bit0=adr_en, bit1=dat_en (R/W)
    localparam logic [A-1:0] ADDR_IRQ      = 'h20; // bit0=pending (W1C), bit1=enable (R/W)

    // AXI4-Lite response codes
    localparam logic [1:0]   AXI_RESP_OKAY   = 2'b00;
    localparam logic [1:0]   AXI_RESP_SLVERR = 2'b10;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Register file (flip-flop outputs)
    reg  [SC-1:0]   r_cmd;             // CMD       register
    reg  [SA-1:0]   r_adr;             // ADR       register
    reg  [SD-1:0]   r_wdata;           // WDATA     register
    reg  [CSW-1:0]  r_cs_sel;          // CS_SEL    register
    reg             r_adr_en;          // PHASE_EN[0]
    reg             r_dat_en;          // PHASE_EN[1]
    reg             r_irq_enable;      // IRQ[1]
    reg             r_irq_pending;     // IRQ[0] (sticky; set on busy→idle edge, W1C)
    reg             r_busy_prev;       // For busy → idle edge detect
    reg             r_start_request;   // Latched start request (cleared when consumed)

    // AXI write capture
    reg             r_aw_done;         // AW handshake completed and address latched
    reg             r_w_done;          // W  handshake completed and data latched
    reg  [    7:0]  r_wsel;            // Latched write address, one WSEL_* bit per register
    reg             r_wcs_ok;          // Latched write data names a CS line (< NUM_CS)
    reg  [  D-1:0]  r_wdata_axi;       // Latched AXI write data

    // Bits of r_wsel. The write address and the CS_SEL range check are decoded when
    // AW and W are accepted, so the commit below tests flops instead of comparing the
    // full address and data. No bit set: unmapped offset.
    localparam int WSEL_CMD = 0, WSEL_ADR = 1, WSEL_WDATA = 2, WSEL_CTRL = 3,
                   WSEL_CS_SEL = 4, WSEL_PHASE_EN = 5, WSEL_IRQ = 6, WSEL_RO = 7;
    reg  [D/8-1:0]  r_wstrb;           // Latched write byte strobes

    // SPI master interconnect
    wire            w_spi_done;        // Master is in S_IDLE (level)
    wire [SD-1:0]   w_spi_dati;        // Captured read data from master
    wire            w_spi_start;       // One-cycle start pulse to master

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Drive a one-cycle start pulse: request is latched in WRITE_PATH, gated by `done`
    // so the pulse only fires while the master is idle. The master samples it in S_IDLE
    // and transitions to S_START; on the next clock edge w_spi_done drops, the pulse
    // self-clears, and r_start_request is also cleared by WRITE_PATH.
    assign w_spi_start = r_start_request & w_spi_done;

    // Interrupt is the AND of the sticky pending bit and the enable bit. Software
    // clears the pending bit by writing 1 to IRQ[0]; the level deasserts immediately.
    assign o_irq = r_irq_pending & r_irq_enable;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Write path — latch AW and W independently, commit when both received.
    // Also handles: start-request consumption, IRQ rising-edge set (busy→idle),
    // and the per-cycle r_busy_prev shadow used for that edge detect.
    always_ff @(posedge i_clk, negedge i_rst_n) begin : WRITE_PATH
        if (!i_rst_n) begin
            o_s_axi_awready <= 1'b1;
            o_s_axi_wready  <= 1'b1;
            o_s_axi_bvalid  <= 1'b0;
            o_s_axi_bresp   <= AXI_RESP_OKAY;
            r_aw_done       <= 1'b0;
            r_w_done        <= 1'b0;
            r_wsel          <= '0;
            r_wcs_ok        <= 1'b0;
            r_wdata_axi     <= '0;
            r_wstrb         <= '0;
            r_cmd           <= '0;
            r_adr           <= '0;
            r_wdata         <= '0;
            r_start_request <= 1'b0;
            r_cs_sel        <= '0;
            r_adr_en        <= 1'b1;       // Default: full CMD+ADR+DATA transaction
            r_dat_en        <= 1'b1;
            r_irq_enable    <= 1'b0;       // IRQ disabled out of reset
            r_irq_pending   <= 1'b0;
            r_busy_prev     <= 1'b0;
        end
        else begin
            // Clear the start request as soon as the master leaves IDLE (it
            // accepted the pulse). Stays cleared once consumed.
            if (r_start_request && !w_spi_done)
                r_start_request <= 1'b0;

            // Accept write address
            if (i_s_axi_awvalid && o_s_axi_awready) begin
                r_wsel[WSEL_CMD]      <= (i_s_axi_awaddr == ADDR_CMD);
                r_wsel[WSEL_ADR]      <= (i_s_axi_awaddr == ADDR_ADR);
                r_wsel[WSEL_WDATA]    <= (i_s_axi_awaddr == ADDR_WDATA);
                r_wsel[WSEL_CTRL]     <= (i_s_axi_awaddr == ADDR_CTRL);
                r_wsel[WSEL_CS_SEL]   <= (i_s_axi_awaddr == ADDR_CS_SEL);
                r_wsel[WSEL_PHASE_EN] <= (i_s_axi_awaddr == ADDR_PHASE_EN);
                r_wsel[WSEL_IRQ]      <= (i_s_axi_awaddr == ADDR_IRQ);
                r_wsel[WSEL_RO]       <= (i_s_axi_awaddr == ADDR_RDATA) ||
                                         (i_s_axi_awaddr == ADDR_STATUS);
                o_s_axi_awready <= 1'b0;
                r_aw_done       <= 1'b1;
            end
            // Accept write data
            if (i_s_axi_wvalid && o_s_axi_wready) begin
                r_wcs_ok       <= (i_s_axi_wdata < NUM_CS);
                r_wdata_axi    <= i_s_axi_wdata;
                r_wstrb        <= i_s_axi_wstrb;
                o_s_axi_wready <= 1'b0;
                r_w_done       <= 1'b1;
            end
            // Commit write when both address and data have been captured
            if (r_aw_done && r_w_done) begin
                o_s_axi_bresp <= AXI_RESP_OKAY;
                unique case (1'b1)
                    r_wsel[WSEL_CMD]: begin
                        if (r_wstrb[0]) r_cmd <= r_wdata_axi[SC-1:0];
                    end
                    r_wsel[WSEL_ADR]: begin
                        if (r_wstrb[0]) r_adr <= r_wdata_axi[SA-1:0];
                    end
                    r_wsel[WSEL_WDATA]: begin
                        for (int b = 0; b < D/8; b++)
                            if (r_wstrb[b])
                                r_wdata[b*8 +: 8] <= r_wdata_axi[b*8 +: 8];
                    end
                    r_wsel[WSEL_CTRL]: begin
                        // Bit 0 = start. Setting it latches a one-cycle pulse to the
                        // master. Writing 0 is a no-op. Honour byte-0 strobe only.
                        if (r_wstrb[0] && r_wdata_axi[0])
                            r_start_request <= 1'b1;
                    end
                    r_wsel[WSEL_CS_SEL]: begin
                        // Reject an index with no chip-select line: register unchanged, SLVERR.
                        if (r_wstrb[0]) begin
                            if (r_wcs_ok) r_cs_sel      <= r_wdata_axi[CSW-1:0];
                            else          o_s_axi_bresp <= AXI_RESP_SLVERR;
                        end
                    end
                    r_wsel[WSEL_PHASE_EN]: begin
                        if (r_wstrb[0]) begin
                            r_adr_en <= r_wdata_axi[0];
                            r_dat_en <= r_wdata_axi[1];
                        end
                    end
                    r_wsel[WSEL_IRQ]: begin
                        // bit 0 is W1C (write 1 to clear pending); bit 1 is R/W enable.
                        if (r_wstrb[0]) begin
                            if (r_wdata_axi[0]) r_irq_pending <= 1'b0;
                            r_irq_enable <= r_wdata_axi[1];
                        end
                    end
                    r_wsel[WSEL_RO]:
                        ; // RDATA and STATUS are read-only: mapped → OKAY, write data dropped
                    default:
                        o_s_axi_bresp <= AXI_RESP_SLVERR; // Unmapped offset
                endcase
                o_s_axi_bvalid  <= 1'b1;
                r_aw_done       <= 1'b0;
                r_w_done        <= 1'b0;
            end
            // Clear bvalid when the master accepts the response, and only then take the
            // next AW and W (BUG-076: until 2026-12-07 AWREADY/WREADY rose at the commit,
            // so a second write could commit while the first B was pending and lose a
            // response).
            if (o_s_axi_bvalid && i_s_axi_bready) begin
                o_s_axi_bvalid  <= 1'b0;
                o_s_axi_awready <= 1'b1;
                o_s_axi_wready  <= 1'b1;
            end

            // ---------------------------------------------------------------
            // IRQ set: detect busy → idle transition. Written AFTER the W1C
            // clear above so that an idle-edge firing in the same cycle as
            // a software clear is preserved (set-wins-on-collision).
            // ---------------------------------------------------------------
            r_busy_prev <= ~w_spi_done;
            if (r_busy_prev && w_spi_done)
                r_irq_pending <= 1'b1;
        end
    end : WRITE_PATH

    // Read path — single-cycle response
    always_ff @(posedge i_clk, negedge i_rst_n) begin : READ_PATH
        if (!i_rst_n) begin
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
                    ADDR_CMD: begin
                        o_s_axi_rdata <= {{(D-SC){1'b0}}, r_cmd};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_ADR: begin
                        o_s_axi_rdata <= {{(D-SA){1'b0}}, r_adr};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_WDATA: begin
                        o_s_axi_rdata <= r_wdata;
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_RDATA: begin
                        o_s_axi_rdata <= w_spi_dati;
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_CTRL: begin
                        // Start is self-clearing in HW; software always reads 0
                        o_s_axi_rdata <= '0;
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_STATUS: begin
                        o_s_axi_rdata <= {{(D-1){1'b0}}, ~w_spi_done};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_CS_SEL: begin
                        o_s_axi_rdata <= {{(D-CSW){1'b0}}, r_cs_sel};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_PHASE_EN: begin
                        o_s_axi_rdata <= {{(D-2){1'b0}}, r_dat_en, r_adr_en};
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
    spi_master
    #(  .AXI_CLK_IN_MHZ ( AXI_CLK_IN_MHZ ),
        .SPI_CLK_IN_MHZ ( SPI_CLK_IN_MHZ ),
        .SC             ( SC             ),
        .SA             ( SA             ),
        .SD             ( SD             ),
        .CPOL           ( CPOL           ),
        .CPHA           ( CPHA           ),
        .NUM_CS         ( NUM_CS         ),
        .CSW            ( CSW            ))
    u_master
    (   .o_spi_cs       ( o_spi_cs       ),
        .o_spi_sclk     ( o_spi_sclk     ),
        .o_spi_mosi     ( o_spi_mosi     ),
        .i_spi_miso     ( i_spi_miso     ),
        .o_spi_dir      ( o_spi_dir      ),
        // Single-lane only: the quad I/O, dummy-clock and CS-hold options are off
        /* verilator lint_off PINCONNECTEMPTY */
        .o_spi_io       (                ),
        .o_spi_io_oe    (                ),
        .o_spi_held     (                ),
        /* verilator lint_on PINCONNECTEMPTY */
        .i_spi_io       ( 4'b0000        ),
        .i_spi_adr_quad ( 1'b0           ),
        .i_spi_dat_quad ( 1'b0           ),
        .i_spi_dummy    ( 5'd0           ),
        .i_spi_cs_hold  ( 1'b0           ),
        .i_clk          ( i_clk          ),
        .i_rst_n         ( i_rst_n         ),
        .i_spi_start    ( w_spi_start    ),
        .o_spi_done     ( w_spi_done     ),
        .i_spi_dato     ( r_wdata        ),
        .o_spi_dati     ( w_spi_dati     ),
        .i_spi_cmd      ( r_cmd          ),
        .i_spi_adr      ( r_adr          ),
        .i_spi_cs_sel   ( r_cs_sel       ),
        .i_spi_adr_en   ( r_adr_en       ),
        .i_spi_dat_en   ( r_dat_en       ));

endmodule : axim_spi
`default_nettype wire
