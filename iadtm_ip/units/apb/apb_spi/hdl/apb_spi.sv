//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_spi.sv
//  Module:      apb_spi
//  Description:
//      APB slave register-mapped SPI master wrapper around `spi_master`.
//
//  Date:        2026-06-03
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_spi
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer PCLK_IN_MHZ     = 300,
    parameter integer SPI_CLK_IN_MHZ  = 10,
    parameter integer SC              = 8,
    parameter integer SA              = 8,
    parameter integer SD              = 32,
    parameter integer D               = 32,
    parameter integer A               = 8,
    parameter integer O               = 1,
    parameter integer I               = 0,
    parameter integer CPOL            = 0,
    parameter integer CPHA            = 0,
    parameter integer NUM_CS          = 1,
    parameter integer CSW             = (NUM_CS > 1) ? $clog2(NUM_CS) : 1
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                  i_pclk,
    input  wire                  i_presetn,
    //------------------------------------------//---------------------------------------
    // APB interface                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [A-1:0]          i_paddr,
    input  wire [2:0]            i_pprot,
    input  wire [O-1:0]          i_pselx,
    input  wire                  i_penable,
    input  wire                  i_pwrite,
    input  wire [D-1:0]          i_pwdata,
    input  wire [(D/8)-1:0]      i_pstrb,
    output logic                 o_pready,
    output logic [D-1:0]         o_prdata,
    output logic                 o_pslverr,
    //------------------------------------------//---------------------------------------
    // SPI Bus                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [NUM_CS-1:0]     o_spi_cs,
    output wire                  o_spi_sclk,
    output wire                  o_spi_mosi,
    input  wire                  i_spi_miso,
    output wire                  o_spi_dir,
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire                  o_irq
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [A-1:0] ADDR_CMD      = 'h00;
    localparam logic [A-1:0] ADDR_ADR      = 'h04;
    localparam logic [A-1:0] ADDR_WDATA    = 'h08;
    localparam logic [A-1:0] ADDR_RDATA    = 'h0C;
    localparam logic [A-1:0] ADDR_CTRL     = 'h10;
    localparam logic [A-1:0] ADDR_STATUS   = 'h14;
    localparam logic [A-1:0] ADDR_CS_SEL   = 'h18;
    localparam logic [A-1:0] ADDR_PHASE_EN = 'h1C;
    localparam logic [A-1:0] ADDR_IRQ      = 'h20;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [SC-1:0]      r_cmd;
    logic [SA-1:0]      r_adr;
    logic [SD-1:0]      r_wdata;
    logic [CSW-1:0]     r_cs_sel;
    logic               r_adr_en;
    logic               r_dat_en;
    logic               r_irq_enable;
    logic               r_irq_pending;
    logic               r_busy_prev;
    logic               r_start_request;

    logic               w_selected;
    logic               w_access_phase;
    logic               w_apb_write_en;
    logic               w_apb_read_en;
    logic               w_addr_valid;

    logic               w_spi_done;
    logic [SD-1:0]      w_spi_dati;
    logic               w_spi_start;

    logic               w_unused_pprot;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_selected     = i_pselx[I];
    assign w_access_phase = w_selected & i_penable;
    assign w_apb_write_en = w_access_phase & i_pwrite;
    assign w_apb_read_en  = w_access_phase & ~i_pwrite;

    assign w_addr_valid = (i_paddr == ADDR_CMD)      ||
                          (i_paddr == ADDR_ADR)      ||
                          (i_paddr == ADDR_WDATA)    ||
                          (i_paddr == ADDR_RDATA)    ||
                          (i_paddr == ADDR_CTRL)     ||
                          (i_paddr == ADDR_STATUS)   ||
                          (i_paddr == ADDR_CS_SEL)   ||
                          (i_paddr == ADDR_PHASE_EN) ||
                          (i_paddr == ADDR_IRQ);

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
    #(  .AXI_CLK_IN_MHZ ( PCLK_IN_MHZ    ),
        .SPI_CLK_IN_MHZ ( SPI_CLK_IN_MHZ ),
        .SC             ( SC             ),
        .SA             ( SA             ),
        .SD             ( SD             ),
        .CPOL           ( CPOL           ),
        .CPHA           ( CPHA           ),
        .NUM_CS         ( NUM_CS         ),
        .CSW            ( CSW            ))
    u_spi_master
    (   .o_spi_cs       ( o_spi_cs       ),
        .o_spi_sclk     ( o_spi_sclk     ),
        .o_spi_mosi     ( o_spi_mosi     ),
        .i_spi_miso     ( i_spi_miso     ),
        .o_spi_dir      ( o_spi_dir      ),
        .i_clk          ( i_pclk         ),
        .i_rstn         ( i_presetn      ),
        .i_spi_start    ( w_spi_start    ),
        .o_spi_done     ( w_spi_done     ),
        .i_spi_dato     ( r_wdata        ),
        .o_spi_dati     ( w_spi_dati     ),
        .i_spi_cmd      ( r_cmd          ),
        .i_spi_adr      ( r_adr          ),
        .i_spi_cs_sel   ( r_cs_sel       ),
        .i_spi_adr_en   ( r_adr_en       ),
        .i_spi_dat_en   ( r_dat_en       ));

endmodule : apb_spi
`default_nettype wire
