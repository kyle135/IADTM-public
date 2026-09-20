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
// that unit's README before trusting o_device_detect/o_cf_present/
// o_read_pass against real hardware.
//
// Pin locations for i_rst_n / UART / I2C / SRAM / SysACE are bound in
// ml505.ucf (transcribed from the same stock ML505 EDK base-system UCF as
// the clock/LED/switch/button constraints). Ethernet/DDR2/DVI/PCIe are
// still TODO.
//---------------------------------------------------------------------------------------
`default_nettype none
module fpga_top
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       i_clk,                // board clock input (net bound in ml505.ucf)
    input  wire       i_rst_n,               // reset push-button, active-low (net bound in ml505.ucf)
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
    output wire       uart1_tx,              // FPGA TX -> RS232 #1 (net bound in ml505.ucf)
    input  wire       uart1_rx,              // RS232 #1 -> FPGA RX (net bound in ml505.ucf)
    //--------------------------------------//-------------------------------------------
    // RS232 UART #2                        // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire       uart2_tx,              // FPGA TX -> RS232 #2 (net bound in ml505.ucf)
    input  wire       uart2_rx,              // RS232 #2 -> FPGA RX (net bound in ml505.ucf)
    //--------------------------------------//-------------------------------------------
    // IIC EEPROM                           // Descriptions
    //--------------------------------------//-------------------------------------------
    inout  wire       iic_scl,               // I2C serial clock (net bound in ml505.ucf)
    inout  wire       iic_sda,               // I2C serial data (net bound in ml505.ucf)
    //--------------------------------------//-------------------------------------------
    // ZBT SRAM (32-bit data, 24-bit word address, byte enables)  // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [30:7]  sram_a,               // Address bus (net bound in ml505.ucf)
    output wire         sram_cen,             // Chip enable, active-low (net bound in ml505.ucf)
    output wire         sram_oen,             // Output enable, active-low (net bound in ml505.ucf)
    output wire         sram_wen,             // Write enable, active-low (net bound in ml505.ucf)
    output wire [3:0]   sram_ben,             // Byte enable, active-low (net bound in ml505.ucf)
    output wire         sram_adv_ldn,         // Address advance/load, active-low (net bound in ml505.ucf)
    inout  wire [31:0]  sram_dq,              // Bidirectional data bus (net bound in ml505.ucf)
    output wire         sram_zbt_clk_out,     // SRAM clock, forwarded from i_clk (net bound in ml505.ucf)
    input  wire         sram_zbt_clk_fb,      // SRAM clock feedback (net bound in ml505.ucf; not yet used, see README)
    //--------------------------------------//-------------------------------------------
    // SysACE CompactFlash (MPU interface)  // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [6:0]   sysace_mpa,           // Register address (net bound in ml505.ucf)
    output wire         sysace_clk,           // Bus clock, forwarded from i_clk (net bound in ml505.ucf)
    input  wire         sysace_mpirq,         // Interrupt request (net bound in ml505.ucf; not yet used)
    output wire         sysace_cen,           // Chip enable, active-low (net bound in ml505.ucf)
    output wire         sysace_oen,           // Output enable, active-low (net bound in ml505.ucf)
    output wire         sysace_wen,           // Write enable, active-low (net bound in ml505.ucf)
    inout  wire [15:0]  sysace_mpd            // Bidirectional data bus (net bound in ml505.ucf)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire        w_rst_n;                       // Synchronized active-low reset
    reg  [1:0]  r_rst_n_sync = 2'b00;           // Reset synchronizer shift register
    reg  [25:0] r_heartbeat_cnt = 26'd0;        // Heartbeat counter (LED7 blink)
    wire [4:0]  w_btn_clean;                    // Debounced push-buttons

    // SysACE bus clock: ml505.ucf constrains sysace_clk to a 30 ns period
    // (<=~33 MHz), so it cannot be driven from the 100 MHz i_clk directly.
    // Divide by 4 (25 MHz) and run the whole SysACE subsystem on that domain.
    reg  [1:0]  r_sysace_clk_div = 2'b00;
    wire        w_sysace_bus_clk;

    // apb_bist_sequencer <-> ml505_apb_peripherals bus
    wire        w_apb_psel;
    wire        w_apb_penable;
    wire        w_apb_pwrite;
    wire [8:0]  w_apb_paddr;
    wire [31:0] w_apb_pwdata;
    wire [31:0] w_apb_prdata;
    wire        w_apb_pready;
    wire        w_apb_pslverr;

    // BIST results
    wire        w_bist_done;
    wire        w_uart0_pass, w_uart0_fail;
    wire        w_uart1_pass, w_uart1_fail;
    wire        w_i2c_pass,   w_i2c_fail;

    // zbt_sram_controller <-> sram_walking_bist command interface
    wire        w_sram_req;                     // SRAM request
    wire        w_sram_wr_en;                  // SRAM write enable
    wire [23:0] w_sram_addr;                  // SRAM address
    wire [3:0]  w_sram_byte_en;               // SRAM byte enable
    wire [31:0] w_sram_wdata;                  // SRAM write data
    wire [31:0] w_sram_rdata;                  // SRAM read data
    wire        w_sram_rdata_valid;            // SRAM read data valid
    wire [31:0] w_sram_dq_out;                 // SRAM data output
    wire        w_sram_dq_oe;                  // SRAM data output enable
    
    // SRAM BIST results
    wire        w_sram_bist_done;
    wire        w_pattern_pass, w_pattern_fail;
    wire        w_walk_pass,    w_walk_fail;

    // sysace_mpu_controller <-> sysace_bist command interface
    wire        w_sysace_req;
    wire        w_sysace_wr_en;
    wire [6:0]  w_sysace_addr;
    wire [15:0] w_sysace_wdata;
    wire [15:0] w_sysace_rdata;
    wire        w_sysace_rdata_valid;
    wire        w_sysace_busy;
    wire [15:0] w_sysace_mpd_out;
    wire        w_sysace_mpd_oe;

    // SysACE BIST results
    wire        w_sysace_done;
    wire [15:0] w_sysace_version;
    wire        w_sysace_device_detect;
    wire        w_sysace_cf_present;
    wire        w_sysace_read_pass;
    wire        w_sysace_fail;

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
    assign led[4]   = w_sysace_device_detect & ~w_sysace_fail;
    assign led[3]   = w_uart0_fail | w_uart1_fail | w_i2c_fail |
                      w_pattern_fail | w_walk_fail | w_sysace_fail;
    assign led[2]   = w_sysace_cf_present;
    assign led[1:0] = sw[1:0] ^ {2{w_btn_clean[0]}};

    wire w_unused = &{1'b0, w_bist_done, w_apb_pslverr, sw[7:2],
                      w_btn_clean[4:1], sram_zbt_clk_fb, w_sram_bist_done,
                      w_sysace_done, w_sysace_version, w_sysace_read_pass,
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
        .A                   ( 9                ), // 3-bit slot + 6-bit register
        .D                   ( 32               ),
        .UART0_SLOT          ( 3'd0             ),
        .UART1_SLOT          ( 3'd1             ),
        .I2C_SLOT            ( 3'd2             ),
        .TEST_BYTE           ( 8'hA5            ),
        .EEPROM_DEV_ADDR     ( 7'h50            ),
        .EEPROM_MEM_ADDR     ( 8'h00            ),
        .POLL_TIMEOUT        ( 32'd200_000      ),
        .EEPROM_WRITE_WAIT   ( 32'd500_000      ))
    u_bist_sequencer                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ),
        .i_rst_n              ( w_rst_n           ),
        .o_psel              ( w_apb_psel       ),
        .o_penable           ( w_apb_penable    ),
        .o_pwrite            ( w_apb_pwrite     ),
        .o_paddr             ( w_apb_paddr      ),
        .o_pwdata            ( w_apb_pwdata     ),
        .i_prdata            ( w_apb_prdata     ),
        .i_pready            ( w_apb_pready     ),
        .i_pslverr           ( w_apb_pslverr    ),
        .o_done              ( w_bist_done      ),
        .o_uart0_pass        ( w_uart0_pass     ),
        .o_uart0_fail        ( w_uart0_fail     ),
        .o_uart1_pass        ( w_uart1_pass     ),
        .o_uart1_fail        ( w_uart1_fail     ),
        .o_i2c_pass          ( w_i2c_pass       ),
        .o_i2c_fail          ( w_i2c_fail       ));

    ml505_apb_peripherals
    #(  //-----------------------------------------//------------------------------------
        .D                   ( 32               ),
        .CLK_FREQ            ( 100_000_000      ))
    u_apb_peripherals                               //------------------------------------
    (   //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ),
        .i_rst_n              ( w_rst_n           ),
        .i_apb_psel          ( w_apb_psel       ),
        .i_apb_penable       ( w_apb_penable    ),
        .i_apb_pwrite        ( w_apb_pwrite     ),
        .i_apb_paddr         ( w_apb_paddr      ),
        .i_apb_pwdata        ( w_apb_pwdata     ),
        .o_apb_prdata        ( w_apb_prdata     ),
        .o_apb_pready        ( w_apb_pready     ),
        .o_apb_pslverr       ( w_apb_pslverr    ),
        .o_uart0_txd         ( uart1_tx         ),
        .i_uart0_rxd         ( uart1_rx         ),
        .o_uart1_txd         ( uart2_tx         ),
        .i_uart1_rxd         ( uart2_rx         ),
        .t_i2c_scl           ( iic_scl          ),
        .t_i2c_sda           ( iic_sda          ));

    zbt_sram_controller
    #(  
        //-----------------------------------------//------------------------------------
        .AW                  ( 24               ),
        .DW                  ( 32               ))
    u_sram_controller                               //------------------------------------
    (   //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ),
        .i_rst_n              ( w_rst_n           ),
        .i_req               ( w_sram_req       ),
        .i_wr_en             ( w_sram_wr_en     ),
        .i_addr              ( w_sram_addr      ),
        .i_byte_en           ( w_sram_byte_en   ),
        .i_wdata             ( w_sram_wdata     ),
        .o_rdata             ( w_sram_rdata     ),
        .o_rdata_valid       ( w_sram_rdata_valid ),
        .o_sram_a            ( sram_a           ),
        .o_sram_cen_n        ( sram_cen         ),
        .o_sram_oen_n        ( sram_oen         ),
        .o_sram_wen_n        ( sram_wen         ),
        .o_sram_ben_n        ( sram_ben         ),
        .o_sram_adv_ld_n     ( sram_adv_ldn     ),
        .o_sram_dq           ( w_sram_dq_out    ),
        .o_sram_dq_oe        ( w_sram_dq_oe     ),
        .i_sram_dq           ( sram_dq          ));

    sram_walking_bist
    #(  //-----------------------------------------//------------------------------------
        .AW                  ( 24               ),
        .DW                  ( 32               ),
        .PATTERN_ADDR        ( 24'h00_0000      ),
        .WALK_COUNT          ( 64               ))
    u_sram_bist                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ),
        .i_rst_n              ( w_rst_n           ),
        .o_req               ( w_sram_req       ),
        .o_wr_en             ( w_sram_wr_en     ), // Write enable signal for SRAM
        .o_addr              ( w_sram_addr      ), // Address for SRAM access
        .o_byte_en           ( w_sram_byte_en   ), // Byte enable signal for SRAM
        .o_wdata             ( w_sram_wdata     ), // Data to be written to SRAM
        .i_rdata             ( w_sram_rdata     ), // Data read from SRAM
        .i_rdata_valid       ( w_sram_rdata_valid ), // Indicates valid read data from SRAM
        .o_done              ( w_sram_bist_done ), // Indicates completion of the SRAM BIST
        .o_pattern_pass      ( w_pattern_pass   ), // Indicates the pattern test passed
        .o_pattern_fail      ( w_pattern_fail   ), // Indicates the pattern test failed
        .o_walk_pass         ( w_walk_pass      ), // Indicates the walking test passed
        .o_walk_fail         ( w_walk_fail      )); // Indicates the walking test failed

    sysace_mpu_controller
    #(  //-----------------------------------------//------------------------------------
        .AW                  ( 7                ), // Address width for the SYSACE controller
        .DW                  ( 16               ), // Data width for the SYSACE controller
        .SETUP_CYCLES        ( 4                ), // Number of setup cycles for SYSACE transactions
        .STROBE_CYCLES       ( 4                ), // Number of strobe cycles for SYSACE transactions
        .HOLD_CYCLES         ( 4                )) // Number of hold cycles for SYSACE transactions
    u_sysace_controller                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        .i_clk               ( w_sysace_bus_clk ),  // SYSACE bus clock input
        .i_rst_n              ( w_rst_n           ),  // Active-low reset input for SYSACE controller
        .i_req               ( w_sysace_req     ),  // Request signal for SYSACE transactions
        .i_wr_en             ( w_sysace_wr_en   ),  // Write enable signal for SYSACE transactions
        .i_addr              ( w_sysace_addr    ),  // Address for SYSACE transactions
        .i_wdata             ( w_sysace_wdata   ),  // Data to be written for SYSACE transactions
        .o_rdata             ( w_sysace_rdata   ),  // Data read from SYSACE transactions   
        .o_rdata_valid       ( w_sysace_rdata_valid ), // Indicates that the read data is valid
        .o_busy              ( w_sysace_busy    ),  // Indicates that the SYSACE controller is busy
        .o_mpa               ( sysace_mpa       ),  // SYSACE memory page address output
        .o_cen_n             ( sysace_cen       ),  // Chip enable signal for SYSACE
        .o_oen_n             ( sysace_oen       ),  // Output enable signal for SYSACE
        .o_wen_n             ( sysace_wen       ),  // Write enable signal for SYSACE
        .o_sysace_clk        ( sysace_clk       ),  // SYSACE clock output
        .o_mpd_out           ( w_sysace_mpd_out ),  // Multipurpose data output for SYSACE
        .o_mpd_oe            ( w_sysace_mpd_oe  ),  // Multipurpose data output enable for SYSACE
        .i_mpd_in            ( sysace_mpd       ));  // Multipurpose data input for SYSACE

    sysace_bist
    #(  //-----------------------------------------//------------------------------------
        .POLL_TIMEOUT        ( 32'd200_000      ), // Polling timeout for SYSACE BIST
        .DATABUFFER_WORDS    ( 16               )) // Number of words in the SYSACE BIST data buffer
    u_sysace_bist                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        .i_clk               ( w_sysace_bus_clk ), // SYSACE BIST clock
        .i_rst_n              ( w_rst_n           ), // Active-low asynchronous reset
        .o_req               ( w_sysace_req     ), // SYSACE BIST request signal
        .o_wr_en             ( w_sysace_wr_en   ), // SYSACE BIST write enable signal
        .o_addr              ( w_sysace_addr    ), // SYSACE BIST address
        .o_wdata             ( w_sysace_wdata   ), // SYSACE BIST write data
        .i_rdata             ( w_sysace_rdata   ), // SYSACE BIST read data 
        .i_rdata_valid       ( w_sysace_rdata_valid ), // SYSACE BIST read data valid signal
        .i_busy              ( w_sysace_busy    ), // SYSACE BIST busy signal
        .o_done              ( w_sysace_done    ), // SYSACE BIST done signal
        .o_version           ( w_sysace_version ), // SYSACE BIST version
        .o_device_detect     ( w_sysace_device_detect ), // SYSACE BIST device detect signal
        .o_cf_present        ( w_sysace_cf_present ), // SYSACE BIST CF present signal
        .o_read_pass         ( w_sysace_read_pass ), // SYSACE BIST read pass signal
        .o_fail              ( w_sysace_fail    )); // SYSACE BIST fail signal

endmodule
`default_nettype wire
