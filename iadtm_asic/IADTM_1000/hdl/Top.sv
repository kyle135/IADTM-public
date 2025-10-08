


module top
#(
    parameter SRAM_ADDRESS_WIDTH = 18,


)
(   //----------------------------------------------
    // Global Signals
    //----------------------------------------------
    input  wire                          clk,
    input  wire                          rstn,
    //----------------------------------------------
    // SRAM Interface
    //----------------------------------------------
    output wire [SRAM_ADDRESS_WIDTH-1:0] sram_address,
    inout  wire [SRAM_DATA_WIDTH   -1:0] sram_io,
    output wire                          sram_oe,
    output wire                          sram_we,
    output wire                          sram_ce,
    //-------------------------------------------
    // UART0 Interface
    //-------------------------------------------
    inout  wire uart0_txd,
    inout  wire uart0_rxd,
    //-------------------------------------------
    // UART1 Interface
    //-------------------------------------------
    inout  wire uart0_txd,
    inout  wire uart0_rxd,

);

    axi_mm_sram_controller
    #(
        .SRAM_ADDRESS_WIDTH ( SRAM_ADDRESS_WIDTH),
        .SRAM_DATA_WIDTH    ( SRAM_DATA_WIDTH   )
    )
    u_axi_mm_sram_controller_0
    (
        .sram_address       ( sram_address      ), //
        .sram_io            ( sram_io           ), //
        .sram_oe            ( sram_oe           ), //
        .sram_we            ( sram_we           ), //
        .sram_ce            ( sram_ce           )  //
    );





    axi_mm_uart_controller
    #(

    )
    u_axi_mm_uart_controller_0
    (

    
    );


    axi_mm_uart_controller
    #(

    )
    axi_mm_uart_controller_1
    (

    
    );








MIPS_v1