//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_spi_master.sv
//  Module:      axim_spi_master
//  Description: AXI-Lite to SPI master bridge. Implements SPI state machine for command,
//               address, and data transfer. Supports configurable clock rates, bus widths,
//               and 3-wire SPI direction. Write/read operations not fully implemented.
//               Generates SPI signals and handles AXI-side control and data.
//  Date:        2025-07-24
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_spi_master
#(  //----------------------------------------//-----------------------------------------
    // Parameters                             // Descriptions
    //----------------------------------------//-----------------------------------------
    // Clock frequency parameters             //-----------------------------------------
    parameter int        AXI_CLK_IN_MHZ = 300,// AXI clock frequency in MHz
    parameter int        SPI_CLK_IN_MHZ = 10, // SPI clock frequency in MHz
    // SPI bus parameters                     //-----------------------------------------
    parameter int        SC = 8,              // AXI SPI command bus width in bits.
    parameter int        SA = 8,              // AXI SPI address bus width in bits.
    parameter int        SD = 32              // AXI SPI data bus width in bits.
)  (//----------------------------------------//-----------------------------------------
    // SPI Interface                          // Descriptions
    //----------------------------------------//-----------------------------------------
    output reg           SPI_CS,              // Slave Select
    output reg           SPI_SCLK,            // Serial Clock
    output reg           SPI_MOSI,            // Master Out Slave In
    input  wire          SPI_MISO,            // Master In Slave Out
    output reg           SPI_DIR,             // 3-wire SPI Direction
    //----------------------------------------//-----------------------------------------
    // SPI Controller                         // Descriptions
    //----------------------------------------//-----------------------------------------
    input  wire          axi_spi_clk,         // SPI system clock
    input  wire          axi_spi_rstn,        // SPI reset signal
    input  wire          axi_spi_start,       // Start the SPI transaction.
    output reg           axi_spi_done,        // The SPI transaction is done.
    input  wire [SD-1:0] axi_spi_dato,        // Data to be sent to SPI slave
    output reg  [SD-1:0] axi_spi_dati,        // Data captured from SPI slave
    input  wire [SC-1:0] axi_spi_cmd,         // Command to be sent
    input  wire [SA-1:0] axi_spi_adr          // Address to be sent
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------

    localparam int T = SC+SA+SC;
    //
    localparam int WRITE_COMMAND = 8'h01;
    localparam int READ_COMMAND  = 8'h05;
    //
    parameter int  CP = AXI_CLK_IN_MHZ/SPI_CLK_IN_MHZ;
    parameter int  CD = CP / 2;

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        IDLE,
        START,
        OUT_COMMAND,
        OUT_ADDRESS,
        OUT_DATA,
        IN_DATA,
        STOP
    }  spi_state_t;

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    // SPI State-Machine                        //---------------------------------------
    spi_state_t           spi_state_r;          //
    spi_state_t           spi_state_c;          //

    reg  [          31:0] spi_out_sr;           //
    // Counters for clock, command, address and data.
    reg  [$clog2(CD)-1:0] spi_clk_cnt;          // Clock counter
    reg  [$clog2(SC)-1:0] spi_cmd_cnt;          //
    reg  [$clog2(SA)-1:0] spi_adr_cnt;          //
    reg  [$clog2(SD)-1:0] spi_dat_cnt;          //

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always @* begin
        case(spi_state_r)
            IDLE: begin
                // SPI Interface
                SPI_CS          = 1'b1;
                SPI_MOSI        = 1'b0;
                SPI_DIR         = 1'b0;
                // AXI SPI Control/Data
                axi_spi_done    = 1'b1;
                // State-Machine control
                if (axi_spi_start) begin
                    spi_state_c = START;
                end
                else begin
                    spi_state_c = IDLE;
                end
            end
            START: begin
                // AXI SPI Control/Data
                axi_spi_done    = 1'b0;
                // SPI Interface    
                SPI_CS          = 1'b0;
                SPI_MOSI        = 1'b0;
                SPI_DIR         = 1'b1;
                // State-Machine control
                spi_state_c = OUT_COMMAND;
            end
            OUT_COMMAND: begin
                // AXI SPI Control/Data
                axi_spi_done    = 1'b0;
                // SPI interface
                SPI_CS          = 1'b0;
                SPI_MOSI        = spi_out_sr[SC-1];
                SPI_DIR         = 1'b1;
                // State-Machine control
                if ((spi_cmd_cnt) == (SC-1) & SPI_SCLK & (spi_clk_cnt == (CD-1)))
                    spi_state_c = OUT_ADDRESS;
                else
                    spi_state_c = OUT_COMMAND;
            end
            OUT_ADDRESS: begin
                // AXI SPI Control/Data
                axi_spi_done    = 1'b0;
                // SPI Interface    
                SPI_CS          = 1'b0;
                SPI_MOSI        = spi_out_sr[SA-1];
                SPI_DIR         = 1'b1;
                // State-Machine control
                if ((spi_adr_cnt) == (SC-1) & SPI_SCLK & (spi_clk_cnt == (CD-1)))
                    if (axi_spi_cmd == WRITE_COMMAND)
                        spi_state_c = OUT_DATA;
                    else
                        spi_state_c = IN_DATA;
                else
                    spi_state_c = OUT_ADDRESS;
            end
            OUT_DATA: begin
                // AXI SPI Control/Data
                axi_spi_done = 1'b0;
                // SPI Interface    
                SPI_CS          = 1'b0;
                SPI_MOSI        = spi_out_sr[SD-1];  
                SPI_DIR         = 1'b1;              
                // State-Machine control
                if ((spi_dat_cnt == (SD-1)) & SPI_SCLK & (spi_clk_cnt == (CD-1)))
                    spi_state_c = STOP;
                else
                    spi_state_c = OUT_DATA;
            end
            IN_DATA: begin
                // AXI SPI Control/Data
                axi_spi_done    = 1'b0;
                // SPI Interface    
                SPI_CS          = 1'b0;
                SPI_MOSI        = 1'b0;
                SPI_DIR         = 1'b0;
                // State-Machine control
                if ((spi_dat_cnt == (SD-1)) & SPI_SCLK & (spi_clk_cnt == (CD-1)))
                    spi_state_c = STOP;
                else
                    spi_state_c = IN_DATA;
            end
            STOP: begin
                // AXI SPI Control/Data
                axi_spi_done    = 1'b0;
                // SPI Interface
                SPI_CS          = 1'b1;
                SPI_MOSI        = 1'b0;
                SPI_DIR         = 1'b1;
                // State-Machine control
                spi_state_c = IDLE;
            end
            default : begin
                // SPI Interface
                SPI_CS          = 1'b1;
                SPI_MOSI        = 1'b0;
                SPI_DIR         = 1'b1;
                // AXI SPI Control/Data
                axi_spi_done    = 1'b0;
                // State-Machine control
                spi_state_c     = IDLE;
            end
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
     always @(posedge axi_spi_clk, negedge axi_spi_rstn)  begin
        if (~axi_spi_rstn) begin            // IN RESET IN RESET IN RESET IN RESET IN RES
            // SPI Interface                //
            SPI_SCLK        <= 1'b0;        //
            spi_clk_cnt     <= {CD{1'b0}};  //
            // SPI Counters                 //-------------------------------------------
            spi_cmd_cnt     <= {SC{1'b0}};  //
            spi_adr_cnt     <= {SA{1'b0}};  //
            spi_dat_cnt     <= {SD{1'b0}};  //
            // AXI SPI Control/Data         //-------------------------------------------
            axi_spi_dati <= {SD{1'b0}};  //
            // State-Machine control        //-------------------------------------------
            spi_state_r     <= IDLE;        //
        end                                 //
        else begin                          // OUT OF RESET OUT OF RESET OUT OF RESET OUT
            case ({spi_state_c, spi_state_r})
                {OUT_COMMAND, START}: begin : SETUP_FOR_COMMAND
                    spi_cmd_cnt <= 'd0;
                    spi_out_sr  <= axi_spi_cmd;
                end : SETUP_FOR_COMMAND
                {OUT_COMMAND, OUT_COMMAND}: begin : TRANSMITTING_COMMAND
                    if (SPI_SCLK & (spi_clk_cnt == CD-1)) begin
                        spi_cmd_cnt <= spi_cmd_cnt + 'd1;
                        spi_out_sr  <= spi_out_sr << 1;
                    end
                end : TRANSMITTING_COMMAND
                {OUT_ADDRESS, OUT_COMMAND}: begin : SETUP_FOR_ADDRESS
                    if (SPI_SCLK & (spi_clk_cnt == CD-1)) begin
                        spi_adr_cnt <= 'd0;
                        spi_out_sr  <= axi_spi_adr;
                    end
                end : SETUP_FOR_ADDRESS
                {OUT_ADDRESS, OUT_ADDRESS}: begin : TRANSMITTING_ADDRESS
                    if (SPI_SCLK & (spi_clk_cnt == CD-1)) begin
                        spi_adr_cnt <= spi_adr_cnt + 'd1;
                        spi_out_sr  <= spi_out_sr << 1;
                    end
                end : TRANSMITTING_ADDRESS
                {OUT_DATA, OUT_ADDRESS}: begin : SETUP_FOR_TRANSMITTING_DATA
                    if (SPI_SCLK & (spi_clk_cnt == CD-1)) begin
                        spi_dat_cnt <= 'd0;
                        spi_out_sr  <= axi_spi_dato;
                    end
                end : SETUP_FOR_TRANSMITTING_DATA
                {OUT_DATA, OUT_DATA}: begin : TRANSMITTING_DATA
                    if (SPI_SCLK & (spi_clk_cnt == CD-1)) begin
                        spi_dat_cnt <= spi_dat_cnt + 'd1;
                        spi_out_sr  <= spi_out_sr << 1;
                    end
                end : TRANSMITTING_DATA
                {IN_DATA, OUT_ADDRESS}: begin : SETUP_FOR_RECEIVING_DATA
                    if (SPI_SCLK & (spi_clk_cnt == CD-1)) begin
                        spi_dat_cnt <= 'd0;
                        spi_out_sr  <= axi_spi_dato;
                    end
                end : SETUP_FOR_RECEIVING_DATA
                {IN_DATA, IN_DATA}: begin : RECEIVING_DATA
                    if (SPI_SCLK & (spi_clk_cnt == CD-1)) begin
                        spi_dat_cnt <= spi_dat_cnt + 'd1;
                        axi_spi_dati <= (axi_spi_dati << 1) | SPI_MISO;
                    end
                end : RECEIVING_DATA
            endcase

            // SPI Serial Clock Generation with  AXI_CLK_IN_MHZ = 4 and SPI_CLK_IN_MHZ = 1
            //               |_________|         |         |         |         |
            // axi_spi_rstn  |         |\________|_________|_________|_________|_________
            //               |         |         |         |         |         |
            //               | _______ | _______ | _______ | _______ | _______ | ________
            // spi_clk_cnt   |<   0   >|<   0   >|<   1   >|<   2   >|<   3   >|<    0
            //               |         |         |         | ________|_________|
            // SCLK          |_________|_________|_________|/        |         |\________
            if (spi_state_r == START) begin
                spi_clk_cnt <= 'd0;
                SPI_SCLK    <= 1'b0;
            end
            else if ((spi_state_r == OUT_COMMAND) | (spi_state_r == OUT_ADDRESS) | (spi_state_r == OUT_DATA) | (spi_state_r == IN_DATA)) begin
                if (spi_clk_cnt == (CD-1)) begin
                    spi_clk_cnt <= 'd0;
                    SPI_SCLK    <= ~SPI_SCLK;
                end
                else begin
                    spi_clk_cnt <= spi_clk_cnt + 'd1;
                end
            end

            // SPI state-machine
            spi_state_r   <= spi_state_c;
        end
    end
    
    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------

endmodule : axim_spi_master
`default_nettype wire