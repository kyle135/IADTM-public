//---------------------------------------------------------------------------------------
// Top-level FPGA module for the ML505 board with XC5VLX50T FPGA.
//
// Gate 1 (board shell/GPIO): reset synchronization, button debounce, and a
// heartbeat/switch-mirror LED diagnostic.
// Gate 2 (serial + I2C EEPROM): apb_bist_sequencer drives two apb_uart
// instances (RS232 #1/#2, external TXD->RXD loopback jumper required) and one
// apb_i2c instance (IIC EEPROM) through ml505_apb_peripherals, with pass/fail
// results shown on LEDs. There is no CPU on this board yet, so the sequencer
// is the APB bus master.
// Gate 3 (ZBT SRAM): zbt_sram_controller (iadtm_ip/units/memory) drives the
// on-board ZBT SRAM directly (no CPU/bus fabric needed); sram_walking_bist
// runs a data-pattern test plus a walking-address test against it, with
// pass/fail shown on LEDs. zbt_sram_controller does not compensate for PCB
// trace delay via the SRAM's clock-feedback pin (sram_zbt_clk_fb is wired in
// but currently just sunk) - see its README for why.
// Gate 5 (SysACE): sysace_mpu_controller (iadtm_ip/units/peripheral/sysace)
// runs the async MPU bus cycles; sysace_bist attempts device detection, CF
// presence, and a best-effort sector-read sequence. ITS REGISTER MAP IS
// UNVERIFIED (written from memory, not the DS080/UG080 datasheet) - see
// that unit's README before trusting o_dev_detect/o_cf_present/
// o_rd_pass against real hardware.
//
//---------------------------------------------------------------------------------------
`default_nettype none
module fpga_top
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       i_clk,                // board clock input
    input  wire       i_rst_n,              // reset push-button, active-low
    //--------------------------------------//-------------------------------------------
    // Buttons                              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [4:0] btn,                  // push-buttons (ML505 has 5)
    //--------------------------------------//-------------------------------------------
    // Switches                             // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [7:0] sw,                   // DIP switches
    //--------------------------------------//-------------------------------------------
    // LEDs                                 // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [7:0] led,                  // LEDs
    //--------------------------------------//-------------------------------------------
    // RS232 UART #1                        // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire       uart1_tx,             // FPGA TX -> RS232 #1
    input  wire       uart1_rx,             // RS232 #1 -> FPGA RX
    //--------------------------------------//-------------------------------------------
    // RS232 UART #2                        // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire       uart2_tx,             // FPGA TX -> RS232 #2
    input  wire       uart2_rx,             // RS232 #2 -> FPGA RX
    //--------------------------------------//-------------------------------------------
    // IIC EEPROM                           // Descriptions
    //--------------------------------------//-------------------------------------------
    inout  wire       iic_scl,              // I2C serial clock
    inout  wire       iic_sda,              // I2C serial data
    //--------------------------------------//-----------------------------------------
    // ZBT SRAM                             // Descriptions
    //--------------------------------------//-----------------------------------------
    output wire [30:7]  sram_a,             // Address bus
    output wire         sram_cen,           // Chip enable, active-low 
    output wire         sram_oen,           // Output enable, active-low
    output wire         sram_wen,           // Write enable, active-low
    output wire [3:0]   sram_ben,           // Byte enable, active-low
    output wire         sram_adv_ldn,       // Address advance/load, active-low
    inout  wire [31:0]  sram_dq,            // Bidirectional data bus
    output wire         sram_zbt_clk_out,   // SRAM clock, forwarded from i_clk
    input  wire         sram_zbt_clk_fb,    // SRAM clock feedback (net bound in ml505.ucf; not yet used, see README)
    //--------------------------------------//-------------------------------------------
    // SysACE CompactFlash (MPU interface)  // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [6:0]   sysace_mpa,         // Register address
    output wire         sysace_clk,         // Bus clock, forwarded from i_clk
    input  wire         sysace_mpirq,       // Interrupt request (net bound in ml505.ucf; not yet used)
    output wire         sysace_cen,         // Chip enable, active-low
    output wire         sysace_oen,         // Output enable, active-low
    output wire         sysace_wen,         // Write enable, active-low
    inout  wire [15:0]  sysace_mpd          // Bidirectional data bus
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Reset and heartbeat logic            //-------------------------------------------
    wire        w_rst_n;                    // Synchronized active-low reset
    reg  [1:0]  r_rst_n_sync = 2'b00;       // Reset synchronizer shift register
    reg  [25:0] r_heartbeat_cnt = 26'd0;    // Heartbeat counter (LED7 blink)
    wire [4:0]  w_btn_clean;                // Debounced push-buttons
    // SysACE bus clock (derived from i_clk)//-------------------------------------------
    reg  [1:0]  r_sysace_clk_div = 2'b00;   // SysACE clock divider
    wire        w_sysace_bus_clk;           // SysACE bus clock
    // apb_bist_sequencer <-> ml505_apb_peripherals bus
    wire        w_apb_psel;                 // APB peripheral select
    wire        w_apb_penable;              // APB peripheral enable
    wire        w_apb_pwrite;               // APB write enable
    wire [8:0]  w_apb_paddr;                // APB peripheral address
    wire [31:0] w_apb_pwdata;               // APB write data
    wire [31:0] w_apb_prdata;               // APB read data
    wire        w_apb_pready;               // APB ready
    wire        w_apb_pslverr;              // APB slave error
    // BIST results                         //-------------------------------------------
    wire        w_bist_done;                // BIST done
    wire        w_uart0_pass, w_uart0_fail; // UART0 BIST pass/fail
    wire        w_uart1_pass, w_uart1_fail; // UART1 BIST pass/fail
    wire        w_i2c_pass,   w_i2c_fail;   // I2C BIST pass/fail
    // ZBT SRAM controller                  //-------------------------------------------
    wire        w_sram_req;                 // SRAM request
    wire        w_sram_wr_en;               // SRAM write enable
    wire [23:0] w_sram_adr;                 // SRAM address
    wire [3:0]  w_sram_byte_en;             // SRAM byte enable
    wire [31:0] w_sram_wdat;                // SRAM write data
    wire [31:0] w_sram_rdat;                // SRAM read data
    wire        w_sram_rdat_val;            // SRAM read data valid
    wire [31:0] w_sram_dq_out;              // SRAM data output
    wire        w_sram_dq_oe;               // SRAM data output enable
    // SRAM BIST results                    //-------------------------------------------
    wire        w_sram_bist_done;           // SRAM BIST done
    wire        w_pattern_pass;             // SRAM pattern BIST pass
    wire        w_pattern_fail;             // SRAM pattern BIST fail
    wire        w_walk_pass;                // SRAM walking BIST pass
    wire        w_walk_fail;                // SRAM walking BIST fail
    // SYSACE interface signals             //-------------------------------------------
    wire        w_sysace_req;               // SYSACE request
    wire        w_sysace_wr_en;             // SYSACE write enable
    wire [6:0]  w_sysace_adr;               // SYSACE address
    wire [15:0] w_sysace_wdat;              // SYSACE write data
    wire [15:0] w_sysace_rdat;              // SYSACE read data
    wire        w_sysace_rdat_val;          // SYSACE read data valid
    wire        w_sysace_busy;              // SYSACE busy
    wire [15:0] w_sysace_mpd_out;           // SYSACE MPD output
    wire        w_sysace_mpd_oe;            // SYSACE MPD output enable
    // SYSACE BIST results                  //-------------------------------------------
    wire        w_sysace_done;              // SYSACE BIST done
    wire [15:0] w_sysace_ver;               // SYSACE BIST version
    wire        w_sysace_dev_detect;        // SYSACE device detected
    wire        w_sysace_cf_present;        // SYSACE CF present
    wire        w_sysace_rd_pass;           // SYSACE read test pass
    wire        w_sysace_fail;              // SYSACE BIST fail

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_rst_n = r_rst_n_sync[1];

    // ZBT SRAM clock: direct forward of i_clk. A board that needs skew
    // compensation at a higher clock rate should replace this with a Xilinx
    // ODDR/OFDDRRSE-based forwarded-clock primitive; see zbt_sram_controller's
    // README for why that stays out of the vendor-neutral core.
    assign sram_zbt_clk_out = i_clk;
    assign sram_dq          = w_sram_dq_oe ? w_sram_dq_out : {32{1'bz}};

    assign w_sysace_bus_clk = r_sysace_clk_div[1];

    // SysACE bus clock is driven by sysace_mpu_controller (direct forward of
    // i_clk, same simplification as the SRAM clock above).
    assign sysace_mpd  = w_sysace_mpd_oe ? w_sysace_mpd_out : {16{1'bz}};

    // LEDs: heartbeat, per-gate pass/fail (serial cluster / SRAM / SysACE),
    // any-fail, debounced-button/switch diagnostic.
    assign led[7]   = r_heartbeat_cnt[25];
    assign led[6]   = w_uart0_pass & w_uart1_pass & w_i2c_pass;
    assign led[5]   = w_pattern_pass & w_walk_pass;
    assign led[4]   = w_sysace_dev_detect & ~w_sysace_fail;
    assign led[3]   = w_uart0_fail | w_uart1_fail | w_i2c_fail |
                      w_pattern_fail | w_walk_fail | w_sysace_fail;
    assign led[2]   = w_sysace_cf_present;
    assign led[1:0] = sw[1:0] ^ {2{w_btn_clean[0]}};

    wire w_unused = &{1'b0, w_bist_done, w_apb_pslverr, sw[7:2],
                      w_btn_clean[4:1], sram_zbt_clk_fb, w_sram_bist_done,
                      w_sysace_done, w_sysace_ver, w_sysace_rd_pass,
                      sysace_mpirq};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk) begin
        r_rst_n_sync <= {r_rst_n_sync[0], i_rst_n};
    end

    always @(posedge i_clk) begin
        r_heartbeat_cnt <= r_heartbeat_cnt + 26'd1;
    end

    always @(posedge i_clk or negedge w_rst_n) begin
        if (!w_rst_n) r_sysace_clk_div <= 2'b00;
        else          r_sysace_clk_div <= r_sysace_clk_div + 2'b01;
    end

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Manually unrolled (not a genvar generate-for loop): XST 14.7's Verilog
    // parser rejects the localparam-based genvar lowering sv2v emits for a
    // generate-for with an indexed part-select in the loop body.
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce0
        ( .i_clk ( i_clk ), .i_rst_n ( w_rst_n ), .i_raw ( btn[0] ), .o_clean ( w_btn_clean[0] ) );
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce1
        ( .i_clk ( i_clk ), .i_rst_n ( w_rst_n ), .i_raw ( btn[1] ), .o_clean ( w_btn_clean[1] ) );
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce2
        ( .i_clk ( i_clk ), .i_rst_n ( w_rst_n ), .i_raw ( btn[2] ), .o_clean ( w_btn_clean[2] ) );
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce3
        ( .i_clk ( i_clk ), .i_rst_n ( w_rst_n ), .i_raw ( btn[3] ), .o_clean ( w_btn_clean[3] ) );
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce4
        ( .i_clk ( i_clk ), .i_rst_n ( w_rst_n ), .i_raw ( btn[4] ), .o_clean ( w_btn_clean[4] ) );

    apb_bist_sequencer
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                   ( 9                ), // 3-bit slot + 6-bit register
        .D                   ( 32               ), // Data bus width
        .UART0_SLOT          ( 3'd0             ), // UART0 slot index
        .UART1_SLOT          ( 3'd1             ), // UART1 slot index
        .I2C_SLOT            ( 3'd2             ), // I2C slot index
        .TEST_BYTE           ( 8'hA5            ), // Test byte value
        .EEPROM_DEV_ADR      ( 7'h50            ), // EEPROM device address
        .EEPROM_MEM_ADR      ( 8'h00            ), // EEPROM memory address
        .POLL_TIMEOUT        ( 32'd200_000      ), // Poll timeout value
        .EEPROM_WR_WAIT      ( 32'd500_000      )) // EEPROM write wait time
    u_bist_sequencer                               //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Clocks & Resets                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ), // [ 1] Input clock
        .i_rst_n             ( w_rst_n          ), // [ 1] Active low reset
        //-----------------------------------------//------------------------------------
        // APB Interface Signals                   // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_psel              ( w_apb_psel       ), // [ 1] APB select
        .o_penable           ( w_apb_penable    ), // [ 1] APB enable
        .o_pwrite            ( w_apb_pwrite     ), // [ 1] APB write
        .o_paddr             ( w_apb_paddr      ), // [10] APB address
        .o_pwdata            ( w_apb_pwdata     ), // [32] APB write data
        .i_prdata            ( w_apb_prdata     ), // [32] APB read data
        .i_pready            ( w_apb_pready     ), // [ 1] APB ready
        .i_pslverr           ( w_apb_pslverr    ), // [ 1] APB slave error
        //-----------------------------------------//------------------------------------
        // BIST Interface Signals                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_done              ( w_bist_done      ), // [ 1] BIST done
        .o_uart0_pass        ( w_uart0_pass     ), // [ 1] UART0 pass
        .o_uart0_fail        ( w_uart0_fail     ), // [ 1] UART0 fail
        .o_uart1_pass        ( w_uart1_pass     ), // [ 1] UART1 pass
        .o_uart1_fail        ( w_uart1_fail     ), // [ 1] UART1 fail
        .o_i2c_pass          ( w_i2c_pass       ), // [ 1] I2C pass
        .o_i2c_fail          ( w_i2c_fail       ));// [ 1] I2C fail

    ml505_apb_peripherals
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                   ( 32               ), // Data width
        .CLK_FREQ            ( 100_000_000      )) // Clock frequency
    u_apb_peripherals                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ), // [ 1] Global clock
        .i_rst_n             ( w_rst_n          ), // [ 1] Global reset (active low)
        //-----------------------------------------//------------------------------------
        // APB Interface Signals                   // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_apb_psel          ( w_apb_psel       ), // [ 1] APB select
        .i_apb_penable       ( w_apb_penable    ), // [ 1] APB enable signal
        .i_apb_pwrite        ( w_apb_pwrite     ), // [ 1] APB write signal
        .i_apb_paddr         ( w_apb_paddr      ), // [32] APB address
        .i_apb_pwdata        ( w_apb_pwdata     ), // [32] APB write data
        .o_apb_prdata        ( w_apb_prdata     ), // [32] APB read data
        .o_apb_pready        ( w_apb_pready     ), // [ 1] APB ready signal
        .o_apb_pslverr       ( w_apb_pslverr    ), // [ 1] APB slave error signal
        //-----------------------------------------//------------------------------------
        // UART Interface Signals                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_uart0_txd         ( uart1_tx         ), // [ 1] UART0 transmit data
        .i_uart0_rxd         ( uart1_rx         ), // [ 1] UART0 receive data
        .o_uart1_txd         ( uart2_tx         ), // [ 1] UART1 transmit data
        .i_uart1_rxd         ( uart2_rx         ), // [ 1] UART1 receive data
        .t_i2c_scl           ( iic_scl          ), // [ 1] I2C clock
        .t_i2c_sda           ( iic_sda          ));// [ 1] I2C data

    zbt_sram_controller
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AW                  ( 24               ), // Address width
        .DW                  ( 32               )) // Data width
    u_sram_controller                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ), // [ 1] Clock input
        .i_rst_n             ( w_rst_n          ), // [ 1] Active-low reset input
        //-----------------------------------------//------------------------------------
        // SRAM Interface Signals                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_req               ( w_sram_req       ), // [ 1] SRAM request signal
        .i_wr_en             ( w_sram_wr_en     ), // [ 1] SRAM write enable signal
        .i_adr               ( w_sram_adr       ), // [AW] SRAM address
        .i_byte_en           ( w_sram_byte_en   ), // [DW/8] SRAM byte enable signal
        .i_wdat              ( w_sram_wdat      ), // [DW] SRAM write data
        .o_rdat              ( w_sram_rdat      ), // [DW] SRAM read data
        .o_rdat_val          ( w_sram_rdat_val  ), // [ 1] SRAM read data valid signal
        //-----------------------------------------//------------------------------------
        // SRAM Physical Interface Signals         // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_sram_a            ( sram_a           ), // [ 1] SRAM address valid signal
        .o_sram_cen_n        ( sram_cen         ), // [ 1] SRAM chip enable (active low)
        .o_sram_oen_n        ( sram_oen         ), // [ 1] SRAM output enable (active low)
        .o_sram_wen_n        ( sram_wen         ), // [ 1] SRAM write enable (active low)
        .o_sram_ben_n        ( sram_ben         ), // [DW/8] SRAM byte enable (active low)
        .o_sram_adv_ld_n     ( sram_adv_ldn     ), // [ 1] SRAM address valid/load (active low)
        .o_sram_dq           ( w_sram_dq_out    ), // [DW] SRAM data output
        .o_sram_dq_oe        ( w_sram_dq_oe     ), // [ 1] SRAM data output enable
        .i_sram_dq           ( sram_dq          ));// [DW] SRAM data input

    sram_walking_bist
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AW                  ( 24               ), // SRAM address width (bits)
        .DW                  ( 32               ), // SRAM data width (bits)
        .PATTERN_adr         ( 24'h00_0000      ), // Initial pattern address for the SRAM BIST
        .WALK_COUNT          ( 64               )) // Number of walking test iterations
    u_sram_bist                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ), // [ 1] Clock input
        .i_rst_n             ( w_rst_n          ), // [ 1] Active-low reset input
        //-----------------------------------------//------------------------------------
        // SRAM BIST Interface Signals             // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_req               ( w_sram_req       ), // [ 1] Request signal for SRAM BIST
        .o_wr_en             ( w_sram_wr_en     ), // [ 1] Write enable signal for SRAM
        .o_adr               ( w_sram_adr       ), // [24] Address for SRAM access
        .o_byte_en           ( w_sram_byte_en   ), // [ 4] Byte enable signal for SRAM
        .o_wdat              ( w_sram_wdat      ), // [32] Data to be written to SRAM
        .i_rdat              ( w_sram_rdat      ), // [32] Data read from SRAM
        .i_rdat_val          ( w_sram_rdat_val  ), // [ 1] Indicates valid read data from SRAM
        .o_done              ( w_sram_bist_done ), // [ 1] Indicates completion of the SRAM BIST
        .o_pattern_pass      ( w_pattern_pass   ), // [ 1] Indicates the pattern test passed
        .o_pattern_fail      ( w_pattern_fail   ), // [ 1] Indicates the pattern test failed
        .o_walk_pass         ( w_walk_pass      ), // [ 1] Indicates the walking test passed
        .o_walk_fail         ( w_walk_fail      ));// [ 1] Indicates the walking test failed

    sysace_mpu_controller
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AW                  ( 7                ), // Address width for the SYSACE controller
        .DW                  ( 16               ), // Data width for the SYSACE controller
        .SETUP_CYCLES        ( 4                ), // Number of setup cycles for SYSACE transactions
        .STROBE_CYCLES       ( 4                ), // Number of strobe cycles for SYSACE transactions
        .HOLD_CYCLES         ( 4                )) // Number of hold cycles for SYSACE transactions
    u_sysace_controller                            //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( w_sysace_bus_clk ), // [ 1] SYSACE bus clock input
        .i_rst_n             ( w_rst_n          ), // [ 1] Active-low reset input for SYSACE controller
        //-----------------------------------------//------------------------------------
        // SYSACE Controller Interface Signals     // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_req               ( w_sysace_req     ), // [ 1] Request signal for SYSACE transactions
        .i_wr_en             ( w_sysace_wr_en   ), // [ 1] Write enable signal for SYSACE transactions
        .i_adr               ( w_sysace_adr     ), // [ 7] Address for SYSACE transactions
        .i_wdat              ( w_sysace_wdat    ), // [16] Data to be written for SYSACE transactions
        .o_rdat              ( w_sysace_rdat    ), // [16] Data read from SYSACE transactions   
        .o_rdat_val          ( w_sysace_rdat_val), // [ 1] Indicates that the read data is valid
        .o_busy              ( w_sysace_busy    ), // [ 1] Indicates that the SYSACE controller is busy
        //-----------------------------------------//------------------------------------
        // SYSACE Physical Interface Signals       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_mpa               ( sysace_mpa       ), // [ 1] SYSACE memory page address output
        .o_cen_n             ( sysace_cen       ), // [ 1] Chip enable signal for SYSACE
        .o_oen_n             ( sysace_oen       ), // [ 1] Output enable signal for SYSACE
        .o_wen_n             ( sysace_wen       ), // [ 1] Write enable signal for SYSACE
        .o_sysace_clk        ( sysace_clk       ), // [ 1] SYSACE clock output
        .o_mpd_out           ( w_sysace_mpd_out ), // [16] Multipurpose data output for SYSACE
        .o_mpd_oe            ( w_sysace_mpd_oe  ), // [ 1] Multipurpose data output enable for SYSACE
        .i_mpd_in            ( sysace_mpd       ));// [16] Multipurpose data input for SYSACE

    sysace_bist
    #(  //-----------------------------------------//------------------------------------
        .POLL_TIMEOUT        ( 32'd200_000      ), // Polling timeout for SYSACE BIST
        .DATABUFFER_WORDS    ( 16               )) // Number of words in the SYSACE BIST data buffer
    u_sysace_bist                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        .i_clk               ( w_sysace_bus_clk ), // SYSACE BIST clock
        .i_rst_n             ( w_rst_n          ), // [ 1] Active-low asynchronous reset
        .o_req               ( w_sysace_req     ), // [ 1] SYSACE BIST request signal
        .o_wr_en             ( w_sysace_wr_en   ), // [ 1] SYSACE BIST write enable signal
        .o_adr               ( w_sysace_adr     ), // [16] SYSACE BIST address
        .o_wdat              ( w_sysace_wdat    ), // [16] SYSACE BIST write data
        .i_rdat              ( w_sysace_rdat    ), // [16] SYSACE BIST read data 
        .i_rdat_val          ( w_sysace_rdat_val), // [ 1] SYSACE BIST read data valid signal
        .i_busy              ( w_sysace_busy    ), // [ 1] SYSACE BIST busy signal
        .o_done              ( w_sysace_done    ), // [ 1] SYSACE BIST done signal
        .o_ver               ( w_sysace_ver     ), // [ 1] SYSACE BIST version
        .o_dev_detect        ( w_sysace_dev_detect ), // [ 1] SYSACE BIST device detect signal
        .o_cf_present        ( w_sysace_cf_present ), // [ 1] SYSACE BIST CF present signal
        .o_rd_pass           ( w_sysace_rd_pass ), // [ 1] SYSACE BIST read pass signal
        .o_fail              ( w_sysace_fail    )); // [ 1] SYSACE BIST fail signal

endmodule : fpga_top
`default_nettype wire
