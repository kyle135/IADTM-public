//---------------------------------------------------------------------------------------
// ML505 APB peripheral cluster: two apb_uart (RS232 #1/#2) and one apb_i2c (IIC
// EEPROM bus) behind a single APB response mux, decoded on paddr[8:6] the same
// way the Cyclone IV boards' apb_peripherals.sv does. Driven by
// apb_bist_sequencer (fpga_top.sv) since this board has no CPU core yet.
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_apb_peripherals
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D        = 32,            // APB data width in bits
    parameter integer CLK_FREQ = 100_000_000    // APB clock frequency (matches i_clk)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // Peripheral clock
    input  wire         i_rst_n,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // APB slave-facing interface               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_apb_psel,              // APB select from the sequencer
    input  wire         i_apb_penable,           // APB enable from the sequencer
    input  wire         i_apb_pwrite,            // APB write direction
    input  wire [8:0]   i_apb_paddr,             // APB address (slot[8:6] + register[5:0])
    input  wire [D-1:0] i_apb_pwdata,            // APB write data
    output wire [D-1:0] o_apb_prdata,            // APB read data muxed from slots
    output wire         o_apb_pready,            // APB ready muxed from slots
    output wire         o_apb_pslverr,           // APB error muxed from slots
    //------------------------------------------//---------------------------------------
    // External peripheral pins                 // Descriptions
    //------------------------------------------//---------------------------------------
    // slot 0: apb_uart (RS232 #1)              //---------------------------------------
    output wire          o_uart0_txd,            // UART0 transmit data
    input  wire          i_uart0_rxd,            // UART0 receive data
    // slot 1: apb_uart (RS232 #2)              //---------------------------------------
    output wire          o_uart1_txd,            // UART1 transmit data
    input  wire          i_uart1_rxd,            // UART1 receive data
    // slot 2: apb_i2c (IIC EEPROM bus)          //---------------------------------------
    inout  wire          t_i2c_scl,              // I2C serial clock
    inout  wire          t_i2c_sda               // I2C serial data
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire [ 2:0] w_apb_slv_idx;                   // Slot index decoded from address
    wire [ 2:0] w_apb_pselx;                     // Per-slot select (one-hot)
    wire [ 2:0] w_s_pready;                      // Per-slot ready
    wire [ 2:0] w_s_pslverr;                     // Per-slot error
    wire [D-1:0] w_s_prdata [2:0];                // Per-slot read data
    wire         w_i2c_irq;                       // apb_i2c IRQ (unused, sunk)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_apb_slv_idx = i_apb_paddr[8:6];
    assign w_apb_pselx   = i_apb_psel ? (3'b001 << w_apb_slv_idx) : 3'b000;

    assign o_apb_pready  = w_s_pready[w_apb_slv_idx[1:0]];
    assign o_apb_prdata  = w_s_prdata[w_apb_slv_idx[1:0]];
    assign o_apb_pslverr = w_s_pslverr[w_apb_slv_idx[1:0]];

    wire w_unused = &{1'b0, w_i2c_irq};

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    apb_uart
    #(  //---------------------------------//--------------------------------------------
        .CLK_FREQ   ( CLK_FREQ          ),
        .D          ( D                 ),
        .A          ( 8                 ),
        .O          ( 3                 ),
        .I          ( 0                 ))
    u_apb_uart0                            //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n            ),
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .i_pstrb    ( 4'hF              ),
        .o_pready   ( w_s_pready[0]     ),
        .o_prdata   ( w_s_prdata[0]     ),
        .o_pslverr  ( w_s_pslverr[0]    ),
        .o_txd      ( o_uart0_txd       ),
        .i_rxd      ( i_uart0_rxd       ));

    apb_uart
    #(  //---------------------------------//--------------------------------------------
        .CLK_FREQ   ( CLK_FREQ          ),
        .D          ( D                 ),
        .A          ( 8                 ),
        .O          ( 3                 ),
        .I          ( 1                 ))
    u_apb_uart1                            //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n            ),
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .i_pstrb    ( 4'hF              ),
        .o_pready   ( w_s_pready[1]     ),
        .o_prdata   ( w_s_prdata[1]     ),
        .o_pslverr  ( w_s_pslverr[1]    ),
        .o_txd      ( o_uart1_txd       ),
        .i_rxd      ( i_uart1_rxd       ));

    apb_i2c
    #(  //---------------------------------//--------------------------------------------
        .D          ( D                 ),
        .A          ( 8                 ),
        .O          ( 3                 ),
        .I          ( 2                 ),
        .SCL_DIV    ( CLK_FREQ / 400_000), // ~400 kHz fast-mode SCL
        .STRETCH_TO ( 1024              ),
        .FIFO_DEPTH ( 16                ))
    u_apb_i2c                              //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        .i_pclk     ( i_clk             ),
        .i_presetn  ( i_rst_n            ),
        .i_paddr    ( {2'b00, i_apb_paddr[5:0]} ),
        .i_pprot    ( 3'b000            ),
        .i_pselx    ( w_apb_pselx       ),
        .i_penable  ( i_apb_penable     ),
        .i_pwrite   ( i_apb_pwrite      ),
        .i_pwdata   ( i_apb_pwdata      ),
        .i_pstrb    ( 4'hF              ),
        .o_pready   ( w_s_pready[2]     ),
        .o_prdata   ( w_s_prdata[2]     ),
        .o_pslverr  ( w_s_pslverr[2]    ),
        .io_scl     ( t_i2c_scl         ),
        .io_sda     ( t_i2c_sda         ),
        .o_irq      ( w_i2c_irq         ));

endmodule : ml505_apb_peripherals
`default_nettype wire
