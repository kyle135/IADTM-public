
`default_nettype none
module axim_uart_registers
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter CLK_FREQ = 100_000_000,   // Clock frequency in Hz
    // AXI Memory Mapped Parameters          //------------------------------------------
    parameter integer     AXI =  1,          // Read/Write User ID.
    parameter integer     AXA = 32,          // Read/Write Address bus width in bits
    parameter integer     AXL =  8,          // Read/Write Write length bus width in bits
    parameter integer     AXS =  3,          // Read/Write Burst size bus width in bits
    parameter integer     AXT =  2,          // Read/Write Burst type bus width in bits
    parameter integer     AXP =  3,          // Read/Write Protection flags bus width in bits
    parameter integer     AXC =  3,          // Read/Write Cache flags bus width in bits
    parameter integer     AXD = 64,          // Read/Write Data bus width in bits
    parameter integer     AXB = AXD/8,       // Write Byte strobe bus width in bits
    parameter integer     AXR =  2           // Read/Write Response
)  (//---------------------------------------//------------------------------------------
    // AXI Memory Mapped Interface           // Descriptions
    //---------------------------------------//------------------------------------------
    input  wire           m_axim_clk,        // AXI Memory Mapped Clock
    input  wire           m_axim_rst_n,       // AXI Memory Mapped reset, active low
    // Control (AXI-MM domain)               //------------------------------------------
    input  wire [AXA-1:0] m_axim_read_addr,  // AXI Read address
    input  wire [AXL-1:0] m_axim_read_length,// AXI Read length
    input  wire           m_axim_read_start, // AXI Read start signal
    output reg            m_axim_read_busy,  // AXI Read busy signal
    output reg            m_axim_read_done,  // AXI Read done signal
    // AXI Read Address Channel              //------------------------------------------
    output reg  [AXA-1:0] m_axim_araddr,     // AXI Read address
    output reg  [AXL-1:0] m_axim_arlen,      // AXI Read length
    output reg  [AXS-1:0] m_axim_arsize,     // AXI Read burst size
    output reg  [AXT-1:0] m_axim_arburst,    // AXI Read burst type
    output reg            m_axim_arvalid,    // AXI Read address valid
    input  wire           m_axim_arready,    // AXI Read address ready
    // AXI Read Data Channel                 //------------------------------------------
    input  wire [AXD-1:0] m_axim_rdata,      // AXI Read data
    input  wire [AXR-1:0] m_axim_rresp,      // AXI Read response
    input  wire           m_axim_rlast,      // AXI Read last beat of data
    input  wire           m_axim_rvalid,     // AXI Read data valid
    output reg            m_axim_rready,     // AXI Read data ready    
    //---------------------------------------//-----------------------------------------
    // Register Outputs                      // Descriptions
    //---------------------------------------//-----------------------------------------
    // Interrupt Enable Register (IER)       //-----------------------------------------
    output reg            ier_edssi,         // Enhanced Data Set Signal Indicator
    output reg            ier_elsi,          // Enhanced Line Status Indicator
    output reg            ier_etbei,         // Enhanced Transmitter Buffer Empty Indicator
    output reg            ier_erei,          // Enhanced Receiver Error Indicator
    // Line Control Register (LCR)           //-----------------------------------------
    output reg            lcr_dlab,          // Divisor Latch Access Bit
    output reg            lcr_bc,            // Break Control
    output reg            lcr_sp,            // Sticky Parity
    output reg            lcr_eps,           // Even Parity Select
    output reg            lcr_pen,           // Parity Enable
    output reg            lcr_stb,           // Stop Bit Select
    output reg  [    1:0] lcr_wls,           // Word Length Select
    // Line Status Register (LSR)            //------------------------------------------
    input  wire           lsr_rxfifoe,       // [ 7: ] Receiver FIFO error
    input  wire           lsr_temt,          // [ 6: ] Transmitter Empty
    input  wire           lsr_thre,          // [ 5: ] Transmitter Holding Register Empty
    input  wire           lsr_bi,            // [ 4: ] Break Interrupt
    input  wire           lsr_fe,            // [ 3: ] Framing Error
    input  wire           lsr_pe,            // [ 2: ] Parity Error
    input  wire           lsr_oe,            // [ 1: ] Overrun Error
    input  wire           lsr_dr,            // [ 0: ] Data Ready
    
    // 0x10 Modem Control Register (MCR)     //------------------------------------------
    output reg            mcr_afe,           //  Auto Flow Control Enable
    output reg            mcr_loop,          //  Loopback Mode
    output reg            mcr_out2,          //  OUT2
    output reg            mcr_out1,          //  OUT1
    output reg            mcr_rts,           //  Request To Send


    input  wire           transmitter_holding_empty,
    input  wire           receiver_data_available,
    input  wire           receiver_line_status,
    input  wire           character_timeout_indication
);


//    `include "axim_uart_registers.vh"

    //-----------------------------------------------------------------------------------
    // Typedefitions
    //-----------------------------------------------------------------------------------
    typedef enum int {                     // AXI write interface states
        AXIM_WRITE_IDLE,                   // Waiting for AXI write address phase to start
        AXIM_WRITE_ADDRESS,                // AXI write address phase has been completed
        AXIM_WRITE_DATA,                   // AXI write data phase has been completed
        AXIM_WRITE_RESPONSE                // AXI write response phase has been completed
    } axim_wstate_t;                       //--------------------------------------------

    typedef enum int {                     // AXI read interface states
        AXIM_READ_IDLE,                    // Waiting for AXI read address phase to start
        AXIM_READ_ADDRESS,                 // AXI read address phase has been completed
        AXIM_READ_DATA_RESPONSE            // AXI read data response phase has been completed
    } axim_rstate_t;                       //--------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local Signals
    //-----------------------------------------------------------------------------------
    // AXI state variables                  //-------------------------------------------
    axim_rstate_t axim_rstate_r;            // AXI read state (combinatonial)
    axim_rstate_t axim_rstate_c;            // AXI read state (sequential)
    axim_wstate_t axim_wstate_r;            // AXI write state (combinational)
    axim_wstate_t axim_wstate_c;            // AXI write state (sequential)
    // Build information                    //-------------------------------------------
    wire [    4:0] day     = DAY;           // Build day
    wire [    3:0] month   = MONTH;         // Build month
    wire [   11:0] year    = YEAR;          // Build year
    wire [    4:0] hour    = HOUR;          // Build hour
    wire [    5:0] minute  = MINUTE;        // Build minute
    wire [    5:0] second  = SECOND;        // Build second

    // Registered AXI-Memory-Mapped bus     //-------------------------------------------
    reg  [AXA-1:0] axim_araddr_r;           // Registered AXI read address
    reg  [AXA-1:0] axim_awaddr_r;           // Registered AXI write address


    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always @* case (axim_rstate_r)
        AXIM_READ_IDLE: begin
            axim_arready = 1'b1;
            axim_rresp   = 2'b00;
            axim_rvalid  = 1'b0;
            if (axim_arvalid)
                axim_rstate_c = AXIM_READ_ADDRESS;
            else
                axim_rstate_c = AXIM_READ_IDLE;
        end
        AXIM_READ_ADDRESS: begin
            axim_arready = 1'b0;
            axim_rresp   = 2'b00;
            axim_rvalid  = 1'b1;
            if (axim_rready)
                axim_rstate_c = AXIM_READ_DATA_RESPONSE;
            else
                axim_rstate_c = AXIM_READ_ADDRESS;
        end
        AXIM_READ_DATA_RESPONSE : begin
            axim_arready = 1'b0;
            axim_rresp   = 2'b00;
            axim_rvalid  = 1'b0;
            axim_rstate_c = AXIM_READ_IDLE;
        end
        default : begin
            axim_arready = 1'b0;
            axim_rresp   = 2'b00;
            axim_rvalid  = 1'b0;
            axim_rstate_c = AXIM_READ_IDLE;
        end
    endcase

    always @* case (axim_wstate_r)                  // AXI write interface state-machine
        AXIM_WRITE_IDLE: begin                      // Waiting for AXI write address phase to start.
            axim_awready = 1'b1;                    // Accepting write address.
            axim_wready  = 1'b0;                    // Not accepting write data.
            axim_bresp   = {AXR{1'b0}};             // Write response is okay.
            axim_bvalid  = 1'b0;                    // Write response is not valid.
            if (axim_awvalid)                       // Write address is valid.
                axim_wstate_c = AXIM_WRITE_ADDRESS; // If the write address is valid, then we can go to the next state.
            else                                    // Write address is not valid.
                axim_wstate_c = AXIM_WRITE_IDLE;    // Stay in the current state.
        end                                         //-----------------------------------
        AXIM_WRITE_ADDRESS: begin                   // AXI write address phase has been completed.
            axim_awready = 1'b0;                    // Not accepting write address.
            axim_wready  = 1'b1;                    // Ready for write data
            axim_bresp   = 2'b00;                   // Write response is okay.
            axim_bvalid  = 1'b0;                    // Write response is not valid.
            if (axim_wvalid)                        // Write data is valid.
                axim_wstate_c = AXIM_WRITE_DATA;    // If the write data is valid, then we can go to the next state.
            else                                    // Write data is not valid.
                axim_wstate_c = AXIM_WRITE_ADDRESS; // Stay in the current state.
        end                                         //-----------------------------------
        AXIM_WRITE_DATA : begin                     // AXI write data phase has been completed.
            axim_awready = 1'b0;                    // Not accepting write address.
            axim_wready  = 1'b0;                    // Not accepting write data.
            axim_bresp   = 2'b00;                   // Write response is okay.
            axim_bvalid  = 1'b1;                    // Write response is valid.
            if (axim_bready)                        // Write response is ready.
                axim_wstate_c = AXIM_WRITE_RESPONSE;// If the write response is ready, then we can go to the next state.
            else                                    // Write response is not ready.
                axim_wstate_c = AXIM_WRITE_DATA;    // Stay in the current state.
        end                                         //
        AXIM_WRITE_RESPONSE : begin                 //-----------------------------------
            axim_awready  = 1'b0;                   // Not accepting write address.
            axim_wready   = 1'b0;                   // Not accepting write data.
            axim_bresp    = 2'b00;                  // Write response is okay.
            axim_bvalid   = 1'b0;                   // Write response is not valid.
            axim_wstate_c = AXIM_WRITE_IDLE;        //
        end                                         //
        default : begin                             //
            axim_awready  = 1'b0;                   // Not accepting write address.
            axim_wready   = 1'b0;                   // Not accepting write data.
            axim_bresp    = 2'b00;                   // Write response is okay.
            axim_bvalid   = 1'b0;                   // Write response is not valid.
            axim_wstate_c = AXIM_WRITE_IDLE;        // Go back to IDLE.
        end                                         //
    endcase        

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always@(posedge axim_clk) begin
        case(axim_araddr_r)                         // Look at the registers state
            BUILD_INFO_DATE: axim_rdata <= {        //-----------------------------------
                15'd0,                              // [31:12] Reserved
                day   [ 4:0],                       // [20:16] Build day
                month [ 3:0],                       // [15:12] Build month
                year  [11:0]};                      // [11: 0] Build year
            BUILD_INFO_TIME: axim_rdata <= {        //-----------------------------------
                20'd0,                              // [31:12] Reserved
                hour  [ 4:0],                       // [16:12] Build hour
                minute[ 5:0],                       // [11: 6] Build minute
                second[ 5:0]};                      // [ 5: 0] Build second
            ADC_CONFIG: axim_rdata <= {             //-----------------------------------
                axim_adc_srs_rounds,                // [31:24] How often do we Scale, Round, and Saturate
                axim_adc_phm_rounds,                // [23: 8] Number of rounds for phase modulation
                7'b0,                               // [ 7: 1] Reserved       
                axim_adc_doEnableAcq};              // [ 0:  ] When logic '1', this signal enables data acquisition from the ADC.
            ADC_STATUS: axim_rdata <= {             //-----------------------------------
                28'd0,                              // [31: 4] Reserved
                axim_adc_sConfigError,              // [ 3:  ] This flag is asserted if the ADC initialization fails.
                axim_adc_sInitDoneADC,              // [ 2:  ] Flag indicating when the Zmod's ADC initialization is complete.
                axim_adc_sinitDoneClk,              // [ 1:  ] Clock Generator config done successful signal.
                axim_adc_sZmodDcoPLLLock};          // [ 0:  ] Clock Generator PLL lock signal.
            ADC_DMA_1: axim_rdata <= {              //-----------------------------------
                21'd0,                              // Reserved
                axim_adc_write_length,              // [10: 3] ADC number of write transactions
                axim_adc_write_start,               // [  : 2] Start transmission control signal
                axim_adc_write_busy,                // [  : 1] Transmission in progress
                axim_adc_write_done};               // [  : 0] Transmission complete status signal
            ADC_DMA_2: axim_rdata <= {              //-----------------------------------
                axim_adc_write_addr};               // [31: 0] ADC Memory address to read from DAC registers
            DAC_CONFIG: axim_rdata <= {             //-----------------------------------
                30'd0,                              // [31: 3] Reserved
                axim_dac_sDAC_EnIn,                 // [ 1:  ] DAC output relay control.
                axim_dac_sTestMode};                // [ 0:  ] DAC Test Mode control signal.
            DAC_STATUS: axim_rdata <= {             //-----------------------------------
                30'd0,                              // [31: 2] Reserved
                axim_dac_sConfigError,              // [ 1:  ] Asserted if the DAC initialization fails.
                axim_dac_sinitDoneDAC};             // [ 0:  ] DAC Initialization is complete.
            DAC_DMA_1: axim_rdata <= {              //-----------------------------------
                21'd0,                              // Reserved
                axim_dac_read_length,               // [10: 2] DAC number of read transactions
                axim_dac_read_start,                // [  : 2] Start transmission control signal
                axim_dac_read_busy,                 // [  : 1] Transmission in progress
                axim_dac_read_done};                // [  : 0] Transmission complete status signal
            DAC_DMA_2: axim_rdata <= {              //-----------------------------------
                axim_dac_read_addr};                // [31: 0] DAC Memory address to read from
            default:  axim_rdata <= {AXD{1'b0}};
        endcase
    end

    always@(posedge s_axim_clk, negedge s_axim_rst_n) begin
        if (~s_axim_rst_n) begin
            // RBR                          // 0x00 Receiver Buffer Register
            rbr_data <= {D{1'b0}};          // [ 7:0] Receiver Buffer Data
            // THR                          // 0x00 Transmitter Holding Register
            thr_data <= {D{1'b0}};          // [ 7: 0] Transmitter Holding Data
            // IER                          // 0x04 Interrupt Enable Register
            ier_edssi <= 1'b0;              // [ 3: ] Enhanced Data Set Signal Indicator
            ier_elsi <= 1'b0;               // [ 2: ] Enhanced Line Status Indicator
            ier_etbei <= 1'b0;              // [ 1: ] Enhanced Transmitter Buffer Empty Indicator
            ier_erei <= 1'b0;               // [ 0: ] Enhanced Receiver Error Indicator
            // IIR;                         // 0x08 Interrupt Identification Register
            iir_fifo <= 2'b0;               // [ 7:6][RO] FIFO Control Register
            //                              // 00 - Non-FIFO mode.
            //                              // 01 - Reserved.
            //                              // 10 - Reserved.
            //                              // 11 - FIFO's are enabled.
            iir_initd <= 1'b0;              // [ 3:1][RO] Interrupt Type
            //                              // 000 - Reserved
            //                              // 001 - Transmitter holding register empty
            //                              // 010 - Receiver data available
            //                              // 011 - Receiver line status
            //                              // 100 - Reserved
            //                                  // 101 - Reserved
            //                                  // 110 - Character timeout indication.
            //                                  // 111 - Reserved
            iir_ipend <= 1'b0;                  // [  :0][RO] Interrupt Pending
            //                                  // 0 - Interrupts Pending
            //                                  // 1 - Interrupts Not Pending            
            // 0x08 FIFO Control Register (FCR) //---------------------------------------
            fcr_rxfiftl <= 2'b0;                // [ 7:6][WO] Receive FIFO Trigger Level
            fcr_dmamode1 <= 1'b0;               // [ 3: ][WO] DMA Mode 1
            fcr_txclr <= 1'b1;                  // [ 2: ][WO] Transmit FIFO Clear
            fcr_rxclr <= 1'b1;                  // [ 1: ][WO] Receive FIFO Clear
            fcr_fifoen <= 1'b1;                 // [ 0: ][WO] FIFO Enable
            //                                  // 0 - FIFO Disabled
            //                                  // 1 - FIFO Enabled
            // 0x0C Line Control Register (LCR) //---------------------------------------
            lcr_dlab <= 1'b0;                   // [ 7: ] Divisor Latch Access Bit
            lcr_bc <= 1'b0;                     // [ 6: ] Break Control
            lcr_sp <= 1'b0;                     // [ 5: ] Sticky Parity
            lcr_eps <= 1'b0;                    // [ 4: ] Even Parity Select
            lcr_pen <= 1'b0;                    // [ 3: ] Parity Enable
            lcr_stb <= 1'b0;                    // [ 2: ] Stop Bit Select
            lcr_wls <= 2'b00;                   // [ 1:0] Word Length Select
            // 0x14 Line Status Register (LSR)  //---------------------------------------
        end
        else begin
            if (axim_wvalid & axim_wready) begin
                if (axim_awaddr_r == ADC_CONFIG) begin
                    axim_adc_srs_rounds <= axim_wdata[31:24];
                    axim_adc_phm_rounds <= axim_wdata[23:8];
                    axim_adc_doEnableAcq <= axim_wdata[0];
                end

                if (axim_awaddr_r == ADC_DMA_1) begin
                    axim_adc_write_length <= axim_wdata[10:3];
                    axim_adc_write_start <= axim_wdata[2];
                end
                
                if (axim_awaddr_r == ADC_DMA_2) begin
                    axim_adc_write_addr <= axim_wdata[31:0];
                end
                if (axim_awaddr_r == DAC_CONFIG) begin
                    axim_dac_sDAC_EnIn <= axim_wdata[1];
                    axim_dac_sTestMode <= axim_wdata[0];
                end

                if (axim_awaddr_r == DAC_DMA_1) begin
                    axim_dac_read_length <= axim_wdata[10:3];
                    axim_dac_read_start <= axim_wdata[2];
                end

                if (axim_awaddr_r == DAC_DMA_2) begin
                    axim_dac_read_addr <= axim_wdata[31:0];
                end
            end
            else begin
                // These register write and self clearing. So, the start signals are deasserted
                // on the next clock cycle.
                axim_adc_write_start <= 1'b0;
                axim_dac_read_start <= 1'b0;
            end
        end
    end

    always@(posedge axim_clk, negedge axim_rst_n) begin
        if (~axim_rst_n) begin                        // RESET RESET RESET RESET RESET RESE
            axim_awaddr_r <= {AXA{1'b0}};
            axim_araddr_r <= {AXA{1'b0}};
            axim_rstate_r <= AXIM_READ_IDLE;
            axim_wstate_r <= AXIM_WRITE_IDLE;
        end
        else begin
            if (axim_awvalid & axim_awready) axim_awaddr_r <= axim_awaddr;
            if (axim_arvalid & axim_arready) axim_araddr_r <= axim_araddr;

            axim_rstate_r <= axim_rstate_c;
            axim_wstate_r <= axim_wstate_c;
        end
    end


    // always @(posedge axim_clk, negedge axim_rst_n)





    //             reg [31:0] RBR;                         // 0x00 Receiver Buffer Register
    // reg [ 7:0] RBR_DATA;                    // [ 7:0] Receiver Buffer Data
    // reg [31:0] THR;                         // 0x00 Transmitter Holding Register
    // reg [ 7:0] THR_DATA;                    // [ 7: 0] Transmitter Holding Data
    // reg [31:0] IER;                         // 0x04 Interrupt Enable Register
    // reg        IER_EDSSI;                   // [ 3: ] Enhanced Data Set Signal Indicator
    // reg        IER_ELSI;                    // [ 2: ] Enhanced Line Status Indicator
    // reg        IER_ETBEI;                   // [ 1: ] Enhanced Transmitter Buffer Empty Indicator
    // reg        IER_EREI;                    // [ 0: ] Enhanced Receiver Error Indicator
    // reg [31:0] IIR;                         // 0x08 Interrupt Identification Register
    // reg [ 1:0] IIR_FIFO;                    // [ 7:6] FIFO Control Register
    // reg [ 2:0] IIR_INITD;                   // [ 3:1] Interrupt Type
    // reg        IIR_IPEND;                   // [  :0] Interrupt Pending
    // reg [31:0] FCR;                         // 0x08 FIFO Control Register
    // reg [ 1:0] FCR_RXFIFTL;                 // [ 7:6] Receive FIFO Trigger Level
    // reg        FCR_DMAMODE1;                // [ 3: ] DMA Mode 1
    // reg        FCR_TXCLR;                   // [ 2: ] Transmit FIFO Clear
    // reg        FCR_RXCLR;                   // [ 1: ] Receive FIFO Clear
    // reg        FCR_FIFOEN;                  // [ 0: ] FIFO Enable
    // reg [31:0] LCR;                         // 0x0C Line Control Register
    // reg        LCR_DLAB;                    // [ 7: ] Divisor Latch Access Bit
    // reg        LCR_BC;                      // [ 6: ] Break Control
    // reg        LCR_SP;                      // [ 5: ] Sticky Parity
    // reg        LCR_EPS;                     // [ 4: ] Even Parity Select
    // reg        LCR_PEN;                     // [ 3: ] Parity Enable
    // reg        LCR_STB;                     // [ 2: ] Stop Bit Select
    // reg [ 1:0] LCR_WLS;                     // [ 1:0] Word Length SelectXeon E5-2699A v4
    // reg [31:0] MCR;                         // 0x10 Modem Control Register
    // reg        MCR_AFE;                     // [ 5: ] Auto Flow Control Enable
    // reg        MCR_LOOP;                    // [ 4: ] Loopback Mode
    // reg        MCR_OUT2;                    // [ 3: ] OUT2
    // reg        MCR_OUT1;                    // [ 2: ] OUT1
    // reg        MCR_RTS;                     // [ 1: ] Request To Send
    // reg [31:0] LSR;                         // 0x14 Line Status Register
    // reg        LSR_RXFIFOE;                 // [ 7: ] Receiver FIFO error
    // reg        LSR_TEMT;                    // [ 6: ] Transmitter Empty
    // reg        LSR_THRE;                    // [ 5: ] Transmitter Holding Register Empty
    // reg        LSR_BI;                      // [ 4: ] Break Interrupt
    // reg        LSR_FE;                      // [ 3: ] Framing Error
    // reg        LSR_PE;                      // [ 2: ] Parity Error
    // reg        LSR_OE;                      // [ 1: ] Overrun Error 
    // reg        LSR_DR;                      // [ 0: ] Data Ready
    // reg [31:0] MSR;                         // 0x18 Modem Status Register
    // reg        MSR_CD;                      // [ 7: ] Carrier Detect
    // reg        MSR_RI;                      // [ 6: ] Ring Indicator
    // reg        MSR_DSR;                     // [ 5: ] Data Set Ready
    // reg        MSR_CTS;                     // [ 4: ] Clear To Send
    // reg        MSR_DCD;                     // [ 3: ] Data Carrier Detect
    // reg        MSR_TERI;                    // [ 2: ] Trailing edge of RI
    // reg        MSR_DDSR;                    // [ 1: ] Change is DSR indicator bit
    // reg        MSR_DCTS;                    // [ 0: ] Change in CTS indicator bit
    // reg [31:0] MSR;                         // 0x1C Scratch Register
    // reg [ 7:0] MSR_SCR_DATA;                // [ 7:0] Scratch Data
    // reg [31:0] DLL;                         // 0x20 Divisor Latch Low
    // reg [ 7:0] DLL_DLL;                     // [ 7:0] Divisor Latch Low
    // reg [31:0] DLH;                         // 0x24 Divisor Latch High
    // reg [ 7:0] DLH_DLH;                     // [ 7:0] Divisor Latch High
    // reg [31:0] REVID1;                      // 0x28 Revision ID 1
    // reg [31:0] REVID2;                      // 0x2C Revision ID 2
    // reg [31:0] PWREMU_MGMT;                 // 0x30 Power Management Register
    // reg        PWREMU_MGMT_UTRST;           // [14:13] uart Transmitter Reset
    // reg        PWREMU_MGMT_URRST;           // [12:12] uart Receiver Reset
    // reg        PWREMU_MGMT_FREE;            // [ 0: ] uart Free Running mode enabled
    // reg [31:0] MDR;                         // 0x34 Mode Definition Register
    // reg        MDR_OSM_SEL = 0;             // [ 0: ] Oversampling mode selection
    

    
    // reg [31:0] LSR;                         // 0x14 Line Status Register
    // reg        LSR_RXFIFOE;                 // [ 7: ] Receiver FIFO error
    // reg        LSR_TEMT;                    // [ 6: ] Transmitter Empty
    // reg        LSR_THRE;                    // [ 5: ] Transmitter Holding Register Empty
    // reg        LSR_BI;                      // [ 4: ] Break Interrupt
    // reg        LSR_FE;                      // [ 3: ] Framing Error
    // reg        LSR_PE;                      // [ 2: ] Parity Error
    // reg        LSR_OE;                      // [ 1: ] Overrun Error 
    // reg        LSR_DR;                      // [ 0: ] Data Ready
    // reg [31:0] MSR;                         // 0x18 Modem Status Register
    // reg        MSR_CD;                      // [ 7: ] Carrier Detect
    // reg        MSR_RI;                      // [ 6: ] Ring Indicator
    // reg        MSR_DSR;                     // [ 5: ] Data Set Ready
    // reg        MSR_CTS;                     // [ 4: ] Clear To Send
    // reg        MSR_DCD;                     // [ 3: ] Data Carrier Detect
    // reg        MSR_TERI;                    // [ 2: ] Trailing edge of RI
    // reg        MSR_DDSR;                    // [ 1: ] Change is DSR indicator bit
    // reg        MSR_DCTS;                    // [ 0: ] Change in CTS indicator bit
    // reg [31:0] MSR;                         // 0x1C Scratch Register
    // reg [ 7:0] MSR_SCR_DATA;                // [ 7:0] Scratch Data
    // reg [31:0] DLL;                         // 0x20 Divisor Latch Low
    // reg [ 7:0] DLL_DLL;                     // [ 7:0] Divisor Latch Low
    // reg [31:0] DLH;                         // 0x24 Divisor Latch High
    // reg [ 7:0] DLH_DLH;                     // [ 7:0] Divisor Latch High
    // reg [31:0] REVID1;                      // 0x28 Revision ID 1
    // reg [31:0] REVID2;                      // 0x2C Revision ID 2
    // reg [31:0] PWREMU_MGMT;                 // 0x30 Power Management Register
    // reg        PWREMU_MGMT_UTRST;           // [14:13] uart Transmitter Reset
    // reg        PWREMU_MGMT_URRST;           // [12:12] uart Receiver Reset
    // reg        PWREMU_MGMT_FREE;            // [ 0: ] uart Free Running mode enabled
    // reg [31:0] MDR;                         // 0x34 Mode Definition Register
    // reg        MDR_OSM_SEL = 0;             // [ 0: ] Oversampling mode selection    
endmodule : axim_uart_registers
`default_nettype wire
