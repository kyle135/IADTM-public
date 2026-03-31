module axim_spi_master_tb;
    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // SPI bus definitions                      //---------------------------------------
    localparam int SC =  8;                     // SPI command bus width in bits.
    localparam int SA =  8;                     // SPI address bus width in bits.
    localparam int SD = 32;                     // SPI data bus width in bits.
    // SPI Commands                             //---------------------------------------
    localparam int WRITE_COMMAND = 8'h01;
    localparam int READ_COMMAND  = 8'h05;

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    // SPI Signals                              //----------------------------------------
    wire          SPI_CS;                       // Chip select
    wire          SPI_SCLK;                     // Serial clock
    wire          SPI_MOSI;                     // Master out/slaeve in
    bit           SPI_MISO;                     // Master in/slave out
    // AXI SPI Signals                          //----------------------------------------
    bit           axi_spi_clk = 1'b1;           // SPI system clock
    bit           axi_spi_rstn = 1'b0;          // SPI reset signal
    bit           axi_spi_start;                // Start the SPI transaction.
    wire          axi_spi_done;                 // The SPI transaction is done.
    bit  [SD-1:0] axi_spi_dato;                 // Data to be sent to SPI slave
    wire [SD-1:0] axi_spi_dati;                 // Data captured from SPI slave
    bit  [SC-1:0] axi_spi_cmd;                  // Command to be sent
    bit  [SA-1:0] axi_spi_adr;                  // Address to be sent        

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    axim_spi_master
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .SC              ( SC               ), // SPI command bus width in bits.
        .SA              ( SA               ), // SPI address bus width in bits.
        .SD              ( SD               )) // SPI data bus width in bits.
    u_AXIM_SPI_Master                          //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // SPI Interface                       // Direction, Size and Descriptions
        //-------------------------------------//----------------------------------------
        .SPI_CS          ( SPI_CS           ), // [O][1] Chip select
        .SPI_SCLK        ( SPI_SCLK         ), // [O][1] Serial clock
        .SPI_MOSI        ( SPI_MOSI         ), // [O][1] Master out/slave in
        .SPI_MISO        ( SPI_MISO         ), // [I][1] Master in/slave out
        //-------------------------------------//----------------------------------------
        // AXI Lite Register Interface         // Direction, Size and Descriptions
        //-------------------------------------//----------------------------------------
        .axi_spi_clk     ( axi_spi_clk      ), // [I][1] SPI system clock
        .axi_spi_rstn    ( axi_spi_rstn     ), // [I][1] SPI reset signal
        .axi_spi_start   ( axi_spi_start    ), // [I][1] Start the SPI transaction.
        .axi_spi_done    ( axi_spi_done     ), // [O][1] The SPI transaction is done.
        .axi_spi_dato    ( axi_spi_dato     ), // [I][SD] Data to be sent to SPI slave
        .axi_spi_dati    ( axi_spi_dati     ), // [O][SD] Data captured from SPI slave
        .axi_spi_cmd     ( axi_spi_cmd      ), // [I][SA] Command to be sent
        .axi_spi_adr     ( axi_spi_adr      ));// [I][SC] Address to be sent        

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial forever #1.666ns axi_spi_clk = ~axi_spi_clk;

   initial begin : TIMEOUT
        #1ms;
        $display("[TEST][ERROR] Test timed out at %t", $realtime());
        $finish();
    end : TIMEOUT

    initial forever begin : RANDOM_SPI_SLAVE_DATA_GENERATOR
        @(negedge SPI_SCLK);
        SPI_MISO = 1'($random());
    end : RANDOM_SPI_SLAVE_DATA_GENERATOR

    initial begin
        // Change how time is displayed
        $timeformat(-9, 3, " ns");
        // Dump VCD for waveform viewing
        $dumpfile("axim_spi_master.vcd");
        $dumpvars(0, axim_spi_master_tb);
        $dumpon;

        // Initialize values
        SPI_MISO       = 1'b0;
        axi_spi_rstn   = 1'b0;
        axi_spi_cmd    = {SC{1'b0}};
        axi_spi_dato   = {SD{1'b0}};
        axi_spi_adr    = {SA{1'b0}};
        axi_spi_start  = 1'b0;
        // Bring device out of reset.
        repeat(20) @(posedge axi_spi_clk);
        axi_spi_rstn   <= 1'b1;
        @(posedge axi_spi_clk);
        $display("[TEST][INFO] Out of reset @%t.", $realtime());
        
        @(posedge axi_spi_clk);
        axi_spi_cmd  <= WRITE_COMMAND;
        axi_spi_adr  <= SA'($random());
        axi_spi_dato <= SD'($random());
        @(posedge axi_spi_clk);
        $display("[TEST][INFO] WRITE SPI (command 0x%0x) (address 0x%0x) (data 0x%0x) @%t", axi_spi_cmd, axi_spi_adr, axi_spi_dato, $realtime());
        axi_spi_start    <= 1'b1;
        @(posedge axi_spi_clk);
        axi_spi_start    <= 1'b0;
        @(posedge axi_spi_clk);
        while (axi_spi_done !== 1'b1) @(posedge axi_spi_clk);

        @(posedge axi_spi_clk);
        axi_spi_cmd  <= READ_COMMAND;
        axi_spi_adr  <= SA'($random());
        @(posedge axi_spi_clk);
        axi_spi_start    <= 1'b1;
        @(posedge axi_spi_clk);
        axi_spi_start    <= 1'b0;
        @(posedge axi_spi_clk);
        while (axi_spi_done !== 1'b1) @(posedge axi_spi_clk);
        $display("[TEST][INFO] READ SPI (command 0x%0x) (address 0x%0x) (data 0x%0x) @%t", axi_spi_cmd, axi_spi_adr, axi_spi_dati, $realtime());

        #1us;
        $finish();
    end

endmodule : axim_spi_master_tb
