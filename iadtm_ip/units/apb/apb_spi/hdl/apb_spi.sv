//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_spi.sv
//  Module:      apb_spi
//  Description:
//      APB slave register-mapped SPI master wrapper around `spi_master`.
//
//      QSPI (0x24) selects spi_master's quad I/O options for flash reads: ADR_QUAD [0]
//      (address on IO0..IO3), DAT_QUAD [1] (read data on IO0..IO3), CS_HOLD [2] (keep CS
//      asserted after the transaction; a start while it is held clocks one more data
//      word; clearing it releases CS) and DUMMY [7:3] (dummy clocks between address and
//      data). STATUS [1] is high while CS is held. All QSPI fields reset to 0, which is
//      the single-lane behavior. Connect the flash's IO0..IO3 to o_spi_io / o_spi_io_oe /
//      i_spi_io (o_spi_mosi and i_spi_miso remain for single-lane slaves).
//
//  Date:        2026-06-03 (revised 2026-10-27)
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_spi
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer PCLK_IN_MHZ     = 300,    // [ 32] APB clock frequency in MHz
    parameter integer SPI_CLK_IN_MHZ  = 10,     // [ 32] SPI clock frequency in MHz
    parameter integer SC              = 8,      // [  8] SPI command width in bits
    parameter integer SA              = 8,      // [  8] SPI address width in bits
    parameter integer SD              = 32,     // [ 32] SPI data width in bits
    parameter integer D               = 32,     // [ 32] APB data width in bits
    parameter integer A               = 8,      // [  8] APB address width in bits
    parameter integer O               = 1,      // [  1] Number of APB slaves (1 for single slave, >1 for multiple slaves)
    parameter integer I               = 0,      // [  8] APB slave index (0 for single slave, 0..O-1 for multiple slaves)
    parameter integer CPOL            = 0,      // [  1] SPI clock polarity (0=idle low, 1=idle high)
    parameter integer CPHA            = 0,      // [  1] SPI clock phase (0=sample on leading edge, 1=sample on trailing edge)
    parameter integer NUM_CS          = 1,      // [  8] Number of SPI chip selects (1 for single slave, >1 for multiple slaves)
    parameter integer CSW             = (NUM_CS > 1) ? $clog2(NUM_CS) : 1      // [  8] Chip select width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                  i_pclk,        // APB clock
    input  wire                  i_presetn,     // APB active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // APB interface                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [A-1:0]          i_paddr,       // APB address
    input  wire [2:0]            i_pprot,       // APB protection type
    input  wire [O-1:0]          i_pselx,       // APB slave select
    input  wire                  i_penable,     // APB enable
    input  wire                  i_pwrite,      // APB write enable
    input  wire [D-1:0]          i_pwdata,      // APB write data
    input  wire [(D/8)-1:0]      i_pstrb,       // APB write strobe
    output logic                 o_pready,      // APB ready
    output logic [D-1:0]         o_prdata,      // APB read data
    output logic                 o_pslverr,     // APB slave error
    //------------------------------------------//---------------------------------------
    // SPI Bus                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [NUM_CS-1:0]     o_spi_cs,      // SPI chip select
    output wire                  o_spi_sclk,    // SPI clock
    output wire                  o_spi_mosi,    // SPI master out slave in
    input  wire                  i_spi_miso,    // SPI master in slave out
    output wire                  o_spi_dir,     // SPI direction (1=master out, 0=master in)
    output wire [3:0]            o_spi_io,      // SPI I/O lanes IO0..IO3 out (IO0 = MOSI)
    output wire [3:0]            o_spi_io_oe,   // SPI I/O lane output enables
    input  wire [3:0]            i_spi_io,      // SPI I/O lanes IO0..IO3 in
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire                  o_irq          // APB interrupt request
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [A-1:0] ADDR_CMD      = 'h00;  // SPI command register address
    localparam logic [A-1:0] ADDR_ADR      = 'h04;  // SPI address register address
    localparam logic [A-1:0] ADDR_WDATA    = 'h08;  // SPI write data register address
    localparam logic [A-1:0] ADDR_RDATA    = 'h0C;  // SPI read data register address
    localparam logic [A-1:0] ADDR_CTRL     = 'h10;  // SPI control register address
    localparam logic [A-1:0] ADDR_STATUS   = 'h14;  // SPI status register address
    localparam logic [A-1:0] ADDR_CS_SEL   = 'h18;  // SPI chip select register address
    localparam logic [A-1:0] ADDR_PHASE_EN = 'h1C;  // SPI address/data phase enable register address
    localparam logic [A-1:0] ADDR_IRQ      = 'h20;  // SPI interrupt register address
    localparam logic [A-1:0] ADDR_QSPI     = 'h24;  // SPI quad I/O / dummy / CS-hold register address

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // SPI registers                            //---------------------------------------
    logic [ SC-1:0] r_cmd;                      // SPI command register
    logic [ SA-1:0] r_adr;                      // SPI address register
    logic [ SD-1:0] r_wdata;                    // SPI write data register
    logic [CSW-1:0] r_cs_sel;                   // SPI chip select register
    logic           r_adr_en;                   // SPI address phase enable register
    logic           r_dat_en;                   // SPI data phase enable register
    logic           r_irq_enable;               // SPI interrupt enable register
    logic           r_irq_pending;              // SPI interrupt pending register
    logic           r_busy_prev;                // SPI busy previous state register
    logic           r_start_request;            // SPI start request register
    logic           r_adr_quad;                 // SPI quad address register
    logic           r_dat_quad;                 // SPI quad read data register
    logic           r_cs_hold;                  // SPI chip select hold register
    logic [    4:0] r_dummy;                    // SPI dummy clock count register
    // APB interface signals                    //---------------------------------------
    logic           w_selected;                 // APB slave selected
    logic           w_access_phase;             // APB access phase
    logic           w_apb_write_en;             // APB write enable
    logic           w_apb_read_en;              // APB read enable
    logic           w_addr_valid;               // APB address valid
    // SPI interface signals                    //---------------------------------------
    logic           w_spi_done;                 // SPI done signal
    logic [ SD-1:0] w_spi_dati;                 // SPI data input
    logic           w_spi_held;                 // SPI chip select held
    logic           w_spi_start;                // SPI start signal
    // Miscellaneous signals                    //---------------------------------------
    logic           w_unused_pprot;             // Unused APB protection signals

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_selected     = i_pselx[I];                 // APB slave selected
    assign w_access_phase = w_selected & i_penable;     // APB access phase
    assign w_apb_write_en = w_access_phase & i_pwrite;  // APB write enable
    assign w_apb_read_en  = w_access_phase & ~i_pwrite; // APB read enable

    assign w_addr_valid = (i_paddr == ADDR_CMD)      ||
                          (i_paddr == ADDR_ADR)      ||
                          (i_paddr == ADDR_WDATA)    ||
                          (i_paddr == ADDR_RDATA)    ||
                          (i_paddr == ADDR_CTRL)     ||
                          (i_paddr == ADDR_STATUS)   ||
                          (i_paddr == ADDR_CS_SEL)   ||
                          (i_paddr == ADDR_PHASE_EN) ||
                          (i_paddr == ADDR_IRQ)      ||
                          (i_paddr == ADDR_QSPI);

    assign w_spi_start = r_start_request & w_spi_done;
    assign o_irq = r_irq_pending & r_irq_enable;
    assign w_unused_pprot = ^i_pprot;

    always_comb begin : APB_READ_MUX
        o_pready  = 1'b1;
        o_prdata  = '0;
        o_pslverr = 1'b0;

        if (w_selected && w_access_phase) begin
            if (!w_addr_valid)
                o_pslverr = 1'b1;

            if (w_apb_read_en) begin
                unique case (i_paddr)
                    ADDR_CMD: begin
                        o_prdata[SC-1:0] = r_cmd;
                    end
                    ADDR_ADR: begin
                        o_prdata[SA-1:0] = r_adr;
                    end
                    ADDR_WDATA: begin
                        o_prdata = r_wdata;
                    end
                    ADDR_RDATA: begin
                        o_prdata = w_spi_dati;
                    end
                    ADDR_CTRL: begin
                        o_prdata = '0;
                    end
                    ADDR_STATUS: begin
                        o_prdata[0] = ~w_spi_done;
                        o_prdata[1] = w_spi_held;
                    end
                    ADDR_CS_SEL: begin
                        o_prdata[CSW-1:0] = r_cs_sel;
                    end
                    ADDR_PHASE_EN: begin
                        o_prdata[0] = r_adr_en;
                        o_prdata[1] = r_dat_en;
                    end
                    ADDR_IRQ: begin
                        o_prdata[0] = r_irq_pending;
                        o_prdata[1] = r_irq_enable;
                    end
                    ADDR_QSPI: begin
                        o_prdata[0]   = r_adr_quad;
                        o_prdata[1]   = r_dat_quad;
                        o_prdata[2]   = r_cs_hold;
                        o_prdata[7:3] = r_dummy;
                    end
                    default: begin
                    end
                endcase
            end
        end
    end : APB_READ_MUX

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_pclk or negedge i_presetn) begin : REGS
        if (!i_presetn) begin
            r_cmd           <= '0;
            r_adr           <= '0;
            r_wdata         <= '0;
            r_cs_sel        <= '0;
            r_adr_en        <= 1'b1;
            r_dat_en        <= 1'b1;
            r_irq_enable    <= 1'b0;
            r_irq_pending   <= 1'b0;
            r_busy_prev     <= 1'b0;
            r_start_request <= 1'b0;
            r_adr_quad      <= 1'b0;
            r_dat_quad      <= 1'b0;
            r_cs_hold       <= 1'b0;
            r_dummy         <= '0;
        end
        else begin
            if (r_start_request && !w_spi_done)
                r_start_request <= 1'b0;

            if (w_apb_write_en) begin
                unique case (i_paddr)
                    ADDR_CMD: begin
                        if (i_pstrb[0])
                            r_cmd <= i_pwdata[SC-1:0];
                    end

                    ADDR_ADR: begin
                        if (i_pstrb[0])
                            r_adr <= i_pwdata[SA-1:0];
                    end

                    ADDR_WDATA: begin
                        for (int b = 0; b < D/8; b++) begin
                            if (i_pstrb[b])
                                r_wdata[b*8 +: 8] <= i_pwdata[b*8 +: 8];
                        end
                    end

                    ADDR_CTRL: begin
                        if (i_pstrb[0] && i_pwdata[0])
                            r_start_request <= 1'b1;
                    end

                    ADDR_CS_SEL: begin
                        if (i_pstrb[0])
                            r_cs_sel <= i_pwdata[CSW-1:0];
                    end

                    ADDR_PHASE_EN: begin
                        if (i_pstrb[0]) begin
                            r_adr_en <= i_pwdata[0];
                            r_dat_en <= i_pwdata[1];
                        end
                    end

                    ADDR_IRQ: begin
                        if (i_pstrb[0]) begin
                            if (i_pwdata[0])
                                r_irq_pending <= 1'b0;
                            r_irq_enable <= i_pwdata[1];
                        end
                    end

                    ADDR_QSPI: begin
                        if (i_pstrb[0]) begin
                            r_adr_quad <= i_pwdata[0];
                            r_dat_quad <= i_pwdata[1];
                            r_cs_hold  <= i_pwdata[2];
                            r_dummy    <= i_pwdata[7:3];
                        end
                    end

                    default: begin
                    end
                endcase
            end

            r_busy_prev <= ~w_spi_done;
            if (r_busy_prev && w_spi_done)
                r_irq_pending <= 1'b1;
        end
    end : REGS

    //-----------------------------------------------------------------------------------
    // Module instance
    //-----------------------------------------------------------------------------------
    spi_master
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .AXI_CLK_IN_MHZ ( PCLK_IN_MHZ    ), // [ 32] AXI clock frequency in MHz
        .SPI_CLK_IN_MHZ ( SPI_CLK_IN_MHZ ), // [ 32] SPI clock frequency in MHz
        .SC             ( SC             ), // [  8] SPI command width in bits
        .SA             ( SA             ), // [  8] SPI address width in bits
        .SD             ( SD             ), // [ 32] SPI data width in bits
        .CPOL           ( CPOL           ), // [  1] SPI clock polarity (0=idle low, 1=idle high)
        .CPHA           ( CPHA           ), // [  1] SPI clock phase (0=sample on leading edge, 1=sample on trailing edge)
        .NUM_CS         ( NUM_CS         ), // [  8] Number of SPI chip selects (1 for single slave, >1 for multiple slaves)
        .CSW            ( CSW            )) // [  8] Chip select width in bits
    u_spi_master
    (   //----------------------------------//-------------------------------------------
        // Global Signals                   // Size & Descriptions
        //----------------------------------//-------------------------------------------        
        .i_clk          ( i_pclk         ), // [  1] APB clock
        .i_rst_n         ( i_presetn      ), // [  1] APB active-low asynchronous reset
        //----------------------------------//-------------------------------------------
        // SPI Signals                      // Size & Descriptions
        //----------------------------------//-------------------------------------------
        .o_spi_cs       ( o_spi_cs       ), // [NUM_CS] SPI chip select
        .o_spi_sclk     ( o_spi_sclk     ), // [  1] SPI clock
        .o_spi_mosi     ( o_spi_mosi     ), // [  1] SPI master out slave in
        .i_spi_miso     ( i_spi_miso     ), // [  1] SPI master in slave out
        //----------------------------------//-------------------------------------------
        //                                  // Size & Descriptions
        //----------------------------------//-------------------------------------------
        .o_spi_dir      ( o_spi_dir      ), // [  1] SPI direction (1=master out, 0=master in)
        .o_spi_io       ( o_spi_io       ), // [  4] SPI I/O lanes out
        .o_spi_io_oe    ( o_spi_io_oe    ), // [  4] SPI I/O lane output enables
        .i_spi_io       ( i_spi_io       ), // [  4] SPI I/O lanes in
        .i_spi_start    ( w_spi_start    ), // [  1] SPI start signal
        .o_spi_done     ( w_spi_done     ), // [  1] SPI done signal
        .i_spi_dato     ( r_wdata        ), // [ SD] SPI data output
        .o_spi_dati     ( w_spi_dati     ), // [ SD] SPI data input
        .i_spi_cmd      ( r_cmd          ), // [ SC] SPI command
        .i_spi_adr      ( r_adr          ), // [ SA] SPI address
        .i_spi_cs_sel   ( r_cs_sel       ), // [CSW] SPI chip select
        .i_spi_adr_en   ( r_adr_en       ), // [  1] SPI address phase enable
        .i_spi_dat_en   ( r_dat_en       ), // [  1] SPI data phase enable
        .i_spi_adr_quad ( r_adr_quad     ), // [  1] SPI quad address
        .i_spi_dat_quad ( r_dat_quad     ), // [  1] SPI quad read data
        .i_spi_dummy    ( r_dummy        ), // [  5] SPI dummy clocks
        .i_spi_cs_hold  ( r_cs_hold      ), // [  1] SPI chip select hold
        .o_spi_held     ( w_spi_held     ));// [  1] SPI chip select held

endmodule : apb_spi
`default_nettype wire
