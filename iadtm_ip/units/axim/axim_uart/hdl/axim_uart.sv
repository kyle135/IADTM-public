// Author: Kyle D. Gilsdorf




// https://community.silabs.com/s/article/uart-parity-bit?language=en_US
// https://www.allaboutcircuits.com/technical-articles/back-to-basics-the-universal-asynchronous-receiver-transmitter-uart/
// https://www.circuitbasics.com/basics-uart-communication/
// https://www.electronicshub.org/rs232-protocol-basics/
// https://www.analog.com/en/resources/analog-dialogue/articles/uart-a-hardware-communication-protocol.html

// https://tldp.org/HOWTO/Serial-HOWTO.html


`default_nettype none
module axim_uart
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Descriptions
    //---------------------------------------//------------------------------------------
    parameter int         CLK_FREQ = 100000000,    // Clock frequency in Hz
    // AXI Memory Mapped Parameters          //------------------------------------------
    parameter int         AXI =  1,          // Read/Write User ID.
    parameter int         AXA = 32,          // Read/Write Address bus width in bits
    parameter int         AXL =  8,          // Read/Write Write length bus width in bits
    parameter int         AXS =  3,          // Read/Write Burst size bus width in bits
    parameter int         AXT =  2,          // Read/Write Burst type bus width in bits
    parameter int         AXP =  3,          // Read/Write Protection flags bus width in bits
    parameter int         AXC =  3,          // Read/Write Cache flags bus width in bits
    parameter int         AXD = 64,          // Read/Write Data bus width in bits
    parameter int         AXB = AXD/8,       // Write Byte strobe bus width in bits
    parameter int         AXR =  2,          // Read/Write Response
    parameter bit         RATE_PIPE = 1'b0   // 1: the timing generator's multiply has its own clock
)  (//---------------------------------------//------------------------------------------
    // AXI Memory Mapped Interface           // Descriptions
    //---------------------------------------//------------------------------------------
    // AXI Global Signals                   //-------------------------------------------
    input  wire           s_axim_clk,       //
    input  wire           s_axim_rst_n,      //
    // AXI Write Address Channel            //-------------------------------------------
    input  wire [AXA-1:0] s_axim_awaddr,    // Write Address bus
    input  wire [AXL-1:0] s_axim_awlen,     // Write Burst length bus
    input  wire [AXS-1:0] s_axim_awsize,    // Write Burst size bus
    input  wire [AXT-1:0] s_axim_awburst,   // Write Burst type bus
    input  wire           s_axim_awvalid,   // Write address valid signal
    output reg            s_axim_awready,   // Ready for write address
    // AXI Write Data Channel               //-------------------------------------------
    input  wire [AXD-1:0] s_axim_wdata,     // Write data bus
    input  wire [AXB-1:0] s_axim_wstrb,     //
    input  wire           s_axim_wlast,     //
    input  wire           s_axim_wvalid,    //
    output reg            s_axim_wready,    //
    // AXI Write Response Channel           //-------------------------------------------
    output reg  [AXR-1:0] s_axim_bresp,     //
    output reg            s_axim_bvalid,    //
    input  wire           s_axim_bready,    // 
    // AXI Read Address Channel             //-------------------------------------------
    input  wire [AXA-1:0] s_axim_araddr,    // Read Address bus
    input  wire [AXL-1:0] s_axim_arlen,     // Read Burst length bus
    input  wire [AXS-1:0] s_axim_arsize,    // Read Burst size bus
    input  wire [AXT-1:0] s_axim_arburst,   // Read burst type
    input  wire           s_axim_arvalid,   // Read address is valid
    output reg            s_axim_arready,   // Ready for read address
    // AXI Read Data Channel                //-------------------------------------------
    output reg  [AXD-1:0] s_axim_rdata,     //
    output reg  [AXR-1:0] s_axim_rresp,     //
    output reg            s_axim_rvalid,    //
    output reg            s_axim_rlast,     //
    input  wire           s_axim_rready,    //
    //--------------------------------------//-----------------------------------------------
    // uart Signals                         // Descriptions
    //--------------------------------------//-----------------------------------------------
    output wire           TxD,              // Transmit data
    input  wire           RxD               // Receive data
);

    //-----------------------------------------------------------------------------------
    // REWORK (2026-10-07): the AXI slave register logic did not exist at all -
    // awready/wready/bvalid/arready/rvalid/rdata were declared but never driven,
    // so any real AXI master would hang forever waiting on this slave. (The old
    // sibling `axim_uart_registers.sv`, an unrelated register block that never
    // compiled, was removed on 2026-12-08.)
    //
    // This implements a flat register map (mirrors the proven, already-working
    // `apb_uart` unit's register set, re-expressed over AXI4) rather than the
    // banked/DLAB 16550-style map sketched (incomplete, never wired up) in
    // `inc/axim_uart_registers.vh` / `hvl/axim_uart.rdl`:
    //
    //   0x00 TXDATA [ 7:0] RW  write: byte to transmit (also triggers TX if idle);
    //                          read: last byte written
    //   0x04 BAUD   [31:0] RW  baud rate in bits per second (TX and RX); each WSTRB
    //                          bit writes its own byte (FEAT-037: it was [15:0])
    //   0x08 CTRL   [   0] RW  oversampling_mode (0 = 16x, 1 = 13x)
    //               [   1] RW  stop_count (0=1 stop bit, 1=2; RX checks only the first)
    //               [ 3:2] RW  data_count (00=5 .. 11=8 data bits)
    //               [   4] RW  parity_en (1 = a parity bit follows the data bits)
    //               [   5] RW  parity_odd (0 = even parity, 1 = odd parity)
    //               [   9] W   write 1 to clear RX overrun (self-clearing)
    //   0x0C STATUS [   0] R   rx_valid  - a received byte is waiting
    //               [   1] R   clk_en    - UART timing generator enabled
    //               [   2] R   rx_overrun
    //               [   3] R   tx_ready  (~tx_busy)
    //   0x10 RXDATA [ 7:0] R   received byte; reading clears rx_valid
    //
    // Single-beat (AWLEN/ARLEN == 0) register-slave semantics only: one AW/W/B
    // or AR/R exchange is in flight at a time; AW is assumed to arrive before W.
    // Out-of-range addresses decode as SLVERR with no register side effect.
    //
    // RX uses `uart_receiver` on the same timing generator as TX, so BAUD and
    // CTRL apply to both directions (it was `uart_rx_simple` at a fixed 9600
    // 8N1 until BUG-011 was fixed). There are no RX error status bits, so a frame
    // with a low stop bit or a parity mismatch is dropped and never reaches RXDATA.
    //-----------------------------------------------------------------------------------
    localparam logic [5:0] ADDR_TXDATA = 6'h00;
    localparam logic [5:0] ADDR_BAUD   = 6'h04;
    localparam logic [5:0] ADDR_CTRL   = 6'h08;
    localparam logic [5:0] ADDR_STATUS = 6'h0C;
    localparam logic [5:0] ADDR_RXDATA = 6'h10;

    localparam logic [AXR-1:0] RESP_OKAY   = 2'b00;
    localparam logic [AXR-1:0] RESP_SLVERR = 2'b10;

    //-----------------------------------------------------------------------------------
    // Type defintions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { W_IDLE, W_DATA, W_RESP } wstate_t;
    typedef enum logic       { R_IDLE, R_DATA }         rstate_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wstate_t      r_wstate;
    rstate_t      r_rstate;
    reg  [5:0]    r_waddr;
    reg  [5:0]    r_raddr;

    reg           r_oversampling_mode;   // 0=16x oversampling, 1=8x oversampling
    reg  [31:0]   r_baud_rate;           // baud rate in bits per second (TX and RX)
    reg           r_stop_count;          // 0=1 stop bit, 1=2 stop bits
    reg  [ 1:0]   r_data_count;          // 00=5 bits .. 11=8 bits
    reg           r_parity_en;           // 1 = TX sends a parity bit
    reg           r_parity_odd;          // 0 = even parity, 1 = odd parity

    reg  [ 7:0]   r_tx_data;             // byte to transmit
    reg           r_tx_pending;          // staged trigger, fires one cycle after the write
    reg           r_tx_go;               // single-cycle transmit trigger to the FSM
    reg           r_tx_busy;             // wrapper in-flight latch (set on write, cleared on done)
    reg           r_tx_seen_active;      // observed the transmitter actually start the frame

    reg  [ 7:0]   r_rx_data;             // last received byte
    reg           r_rx_valid;            // a received byte is waiting (cleared on RXDATA read)
    reg           r_rx_overrun;          // a byte arrived before the previous one was read

    wire          w_tx_clk;              // transmitter clock (from timing generator)
    wire          w_rx_clk;              // receiver clock (from timing generator)
    wire          w_clk_en;              // UART timing generator clock enable
    wire          w_tx_busy;             // transmitter FSM busy (state != IDLE)
    wire [ 7:0]   w_rx_data;             // received data bits from uart_receiver
    wire          w_rx_valid;            // received-frame pulse from uart_receiver
    wire          w_rx_frame_error;      // that frame's stop bit was low
    wire          w_rx_parity_error;     // that frame's parity bit was wrong

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge s_axim_clk or negedge s_axim_rst_n) begin : REGS
        if (!s_axim_rst_n) begin
            r_wstate       <= W_IDLE;
            s_axim_awready <= 1'b0;
            s_axim_wready  <= 1'b0;
            s_axim_bvalid  <= 1'b0;
            s_axim_bresp   <= RESP_OKAY;
            r_waddr        <= 6'h0;

            r_rstate       <= R_IDLE;
            s_axim_arready <= 1'b0;
            s_axim_rvalid  <= 1'b0;
            s_axim_rlast   <= 1'b0;
            s_axim_rdata   <= {AXD{1'b0}};
            s_axim_rresp   <= RESP_OKAY;
            r_raddr        <= 6'h0;

            r_oversampling_mode <= 1'b0;
            r_baud_rate         <= 32'd9600;
            r_stop_count        <= 1'b0;
            r_data_count        <= 2'b11;
            r_parity_en         <= 1'b0;
            r_parity_odd        <= 1'b0;

            r_tx_data        <= 8'h00;
            r_tx_pending     <= 1'b0;
            r_tx_go          <= 1'b0;
            r_tx_busy        <= 1'b0;
            r_tx_seen_active <= 1'b0;

            r_rx_data    <= 8'h00;
            r_rx_valid   <= 1'b0;
            r_rx_overrun <= 1'b0;
        end
        else begin
            // ---- TX trigger staging (fires one cycle behind the register write) ----
            r_tx_go <= 1'b0;
            if (r_tx_pending) begin
                r_tx_go      <= 1'b1;
                r_tx_pending <= 1'b0;
            end

            // ---- TX in-flight tracking: set on write, cleared when the FSM finishes ----
            if (r_tx_busy) begin
                if (w_tx_busy)
                    r_tx_seen_active <= 1'b1;
                if (r_tx_seen_active && !w_tx_busy)
                    r_tx_busy <= 1'b0;
            end

            // ---- RX capture (frames with an error are dropped) ----
            if (w_rx_valid && !w_rx_frame_error && !w_rx_parity_error) begin
                if (r_rx_valid)
                    r_rx_overrun <= 1'b1;
                r_rx_data  <= w_rx_data;
                r_rx_valid <= 1'b1;
            end

            // ---- AXI write channel: AW -> W -> B (single outstanding, AW before W) ----
            unique case (r_wstate)
                W_IDLE: begin
                    s_axim_awready <= 1'b1;
                    s_axim_bvalid  <= 1'b0;
                    if (s_axim_awvalid && s_axim_awready) begin
                        r_waddr        <= s_axim_awaddr[5:0];
                        s_axim_awready <= 1'b0;
                        r_wstate       <= W_DATA;
                    end
                end
                W_DATA: begin
                    s_axim_wready <= 1'b1;
                    if (s_axim_wvalid && s_axim_wready) begin
                        s_axim_wready <= 1'b0;
                        s_axim_bvalid <= 1'b1;
                        s_axim_bresp  <= RESP_OKAY;
                        unique case (r_waddr)
                            ADDR_TXDATA: begin
                                if (s_axim_wstrb[0] && !r_tx_busy) begin
                                    r_tx_data        <= s_axim_wdata[7:0];
                                    r_tx_busy        <= 1'b1;
                                    r_tx_pending     <= 1'b1;
                                    r_tx_seen_active <= 1'b0;
                                end
                            end
                            ADDR_BAUD: begin
                                if (s_axim_wstrb[0]) r_baud_rate[ 7: 0] <= s_axim_wdata[ 7: 0];
                                if (s_axim_wstrb[1]) r_baud_rate[15: 8] <= s_axim_wdata[15: 8];
                                if (s_axim_wstrb[2]) r_baud_rate[23:16] <= s_axim_wdata[23:16];
                                if (s_axim_wstrb[3]) r_baud_rate[31:24] <= s_axim_wdata[31:24];
                            end
                            ADDR_CTRL: begin
                                if (s_axim_wstrb[0]) begin
                                    r_oversampling_mode <= s_axim_wdata[0];
                                    r_stop_count        <= s_axim_wdata[1];
                                    r_data_count        <= s_axim_wdata[3:2];
                                    r_parity_en         <= s_axim_wdata[4];
                                    r_parity_odd        <= s_axim_wdata[5];
                                end
                                if (s_axim_wstrb[1] && s_axim_wdata[9])
                                    r_rx_overrun <= 1'b0;
                            end
                            default: s_axim_bresp <= RESP_SLVERR;
                        endcase
                        r_wstate <= W_RESP;
                    end
                end
                W_RESP: begin
                    if (s_axim_bvalid && s_axim_bready) begin
                        s_axim_bvalid <= 1'b0;
                        r_wstate      <= W_IDLE;
                    end
                end
                default: r_wstate <= W_IDLE;
            endcase

            // ---- AXI read channel: AR -> R (single outstanding, single beat) ----
            unique case (r_rstate)
                R_IDLE: begin
                    s_axim_arready <= 1'b1;
                    s_axim_rvalid  <= 1'b0;
                    s_axim_rlast   <= 1'b0;
                    if (s_axim_arvalid && s_axim_arready) begin
                        r_raddr        <= s_axim_araddr[5:0];
                        s_axim_arready <= 1'b0;
                        r_rstate       <= R_DATA;
                    end
                end
                R_DATA: begin
                    s_axim_rvalid <= 1'b1;
                    s_axim_rlast  <= 1'b1;
                    // Load RDATA/RRESP once, in the clock RVALID rises, so they hold while
                    // the master stalls RREADY (AXI). Until 2026-12-07 they were reloaded
                    // every clock, so a stalled STATUS read could change under RVALID
                    // (clk_en toggles every baud tick).
                    if (!s_axim_rvalid) begin
                        unique case (r_raddr)
                            ADDR_TXDATA: begin
                                s_axim_rdata <= {{(AXD-8){1'b0}}, r_tx_data};
                                s_axim_rresp <= RESP_OKAY;
                            end
                            ADDR_BAUD: begin
                                s_axim_rdata <= {{(AXD-32){1'b0}}, r_baud_rate};
                                s_axim_rresp <= RESP_OKAY;
                            end
                            ADDR_CTRL: begin
                                s_axim_rdata <= {{(AXD-6){1'b0}}, r_parity_odd, r_parity_en, r_data_count, r_stop_count, r_oversampling_mode};
                                s_axim_rresp <= RESP_OKAY;
                            end
                            ADDR_STATUS: begin
                                s_axim_rdata <= {{(AXD-4){1'b0}}, ~r_tx_busy, r_rx_overrun, w_clk_en, r_rx_valid};
                                s_axim_rresp <= RESP_OKAY;
                            end
                            ADDR_RXDATA: begin
                                s_axim_rdata <= {{(AXD-8){1'b0}}, r_rx_data};
                                s_axim_rresp <= RESP_OKAY;
                            end
                            default: begin
                                s_axim_rdata <= {AXD{1'b0}};
                                s_axim_rresp <= RESP_SLVERR;
                            end
                        endcase
                    end
                    if (s_axim_rvalid && s_axim_rready) begin
                        s_axim_rvalid <= 1'b0;
                        s_axim_rlast  <= 1'b0;
                        r_rstate      <= R_IDLE;
                        if (r_raddr == ADDR_RXDATA)
                            r_rx_valid <= 1'b0;
                    end
                end
                default: r_rstate <= R_IDLE;
            endcase
        end
    end : REGS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    uart_timing_generator
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLK_FREQ           ( CLK_FREQ          ), // Clock frequency in Hz
        .RATE_PIPE          ( RATE_PIPE         )) // The rate's multiply in a clock of its own
    u_AXIM_UART_TimingGenerator                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk                ( s_axim_clk        ), // [I][1] Clock signal
        .rst_n              ( s_axim_rst_n      ), // [I][1] Active low reset
        //-----------------------------------------//------------------------------------
        // Configuration Signals                   // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .baud_rate          ( r_baud_rate       ), // [I][32] Baud rate for uart communication
        .oversampling_mode  ( r_oversampling_mode), // [I][1] Oversampling mode (0: 16x, 1: 13x)
        //-----------------------------------------//------------------------------------
        // Timing Strobes and clocks               // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .tx_clk             ( w_tx_clk          ), // [O][1] Transmit clock signal
        .rx_clk             ( w_rx_clk          ), // [O][1] Receive clock signal
        .clk_en             ( w_clk_en          ));// [O][1] Clock enable signal

    uart_transmitter
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Descriptions
        //------------------------------------------//-----------------------------------
        .CLK_FREQ           ( CLK_FREQ           ), // Clock frequency in hertz
        .D                  ( 8                  )) // Width of the data bus
    u_AXIM_UART_Transmitter                         //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           //  Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .clk                ( s_axim_clk         ), // [I][1] Clock Signal
        .rst_n              ( s_axim_rst_n       ), // [I][1] Reset (Active-Low)
        //------------------------------------------//-----------------------------------
        // Configuration and Status Signals         // Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .oversampling_mode  ( r_oversampling_mode), // [I][1] Oversampling mode
        .baud_rate          ( r_baud_rate        ), // [I][32] Baud rate
        .stop_count         ( r_stop_count       ), // [I][1] Stop bit count
        .data_count         ( r_data_count       ), // [I][2] Data bit count
        .parity_en          ( r_parity_en        ), // [I][1] Send a parity bit
        .parity_odd         ( r_parity_odd       ), // [I][1] Parity sense (0 even, 1 odd)
        .transmit           ( r_tx_go            ), // [I][1] Transmit signal
        .parallel_in        ( r_tx_data          ), // [I][8] Byte to transmit
        .parallel_in_valid  ( r_tx_go            ), // [I][1] Parallel input data valid
        .tx_clk             ( w_tx_clk           ), // [I][1] Transmit clock
        //------------------------------------------//-----------------------------------
        // External uart Signals                    // Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .TxD                ( TxD                ), // [O][1] Serial Transmit Data
        .o_busy             ( w_tx_busy          ));// [O][1] Transmitter FSM busy (state != IDLE)

    uart_receiver
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Descriptions
        //------------------------------------------//-----------------------------------
        .CLK_FREQ           ( CLK_FREQ           ), // Clock frequency in hertz
        .D                  ( 8                  )) // Width of the data bus
    u_AXIM_UART_Receiver                            //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           //  Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .clk                ( s_axim_clk         ), // [I][1] Clock Signal
        .rst_n              ( s_axim_rst_n       ), // [I][1] Reset (Active-Low)
        //------------------------------------------//-----------------------------------
        // Configuration Signals                    // Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .oversampling_mode  ( r_oversampling_mode), // [I][1] Oversampling mode
        .baud_rate          ( r_baud_rate        ), // [I][32] Baud rate
        .stop_count         ( r_stop_count       ), // [I][1] Stop bit count (RX checks the first)
        .data_count         ( r_data_count       ), // [I][2] Data bit count
        .parity_en          ( r_parity_en        ), // [I][1] Expect a parity bit
        .parity_odd         ( r_parity_odd       ), // [I][1] Parity sense (0 even, 1 odd)
        .rx_clk             ( w_rx_clk           ), // [I][1] Receive clock
        //------------------------------------------//-----------------------------------
        // External uart Signals                    // Direction, Size & Descriptions
        //------------------------------------------//-----------------------------------
        .RxD                ( RxD                ), // [I][1] Serial Receive Data
        .parallel_out       ( w_rx_data          ), // [O][8] Received data bits
        .parallel_out_valid ( w_rx_valid         ), // [O][1] One-cycle pulse per frame
        .o_frame_error      ( w_rx_frame_error   ), // [O][1] Frame's stop bit was low
        .o_parity_error     ( w_rx_parity_error  ));// [O][1] Frame's parity bit was wrong

endmodule : axim_uart
`default_nettype wire
