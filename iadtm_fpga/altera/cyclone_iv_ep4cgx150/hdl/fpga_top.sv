//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        fpga_top.sv
//  Module:      fpga_top
//  Target:      "XU" Cyclone IV GX core board (EP4CGX150DF27I7, 672-FBGA)
//                 + custom I/O daughterboard on J4/J5
//  Source:      Core board: AliExpress Cyclone IV GX core board, sch Rev 1.0 / 2010-06
//
//  Description:
//      Top-level wrapper for the quad-core MIPS32 (4× mips32_1x4) SoC on the EP4CGX150 GX
//      core board with the custom I/O daughterboard. Multi-core variant with per-core
//      4KB I-caches and shared AHB arbiters. All cores share 256 Mbit SDRAM, 12-bit VGA,
//      dual PS/2 (keyboard + mouse), and SPI-NOR (BIOS) + microSD (disk) memory tier.
//
//      Memory hierarchy:
//        Block RAM (M9K) - boot ROM @ 0x1FC0_0000, caches/scratch (fastest).
//        SDR SDRAM       - 256 Mbit (16M x 16) on the CORE board, main memory.
//        SPI-NOR flash   - BIOS, on the I/O board (QSPI-capable).
//        microSD         - "disk", on the I/O board (4-bit SD mode).
//
//      Peripheral window map (64-byte slots, on the d_ port, HADDR[31:16]==0x1000):
//          0x1000_0000 .. 0x1000_003F   apb_vga (12-bit RGB)   (slot 0)
//          0x1000_0040 .. 0x1000_007F   apb_ps2 keyboard       (slot 1)
//          0x1000_0080 .. 0x1000_00BF   apb_uart               (slot 2)
//          0x1000_00C0 .. 0x1000_00FF   apb_i2c bus 0          (slot 3)
//          0x1000_0100 .. 0x1000_013F   apb_i2c bus 1          (slot 4)
//          0x1000_0140 .. 0x1000_017F   apb_ps2 mouse          (slot 5)  >>NEW<<
//          0x1000_0180 .. 0x1000_01BF   apb_spi_nor (BIOS)     (slot 6)  >>NEW<<
//          0x1000_01C0 .. 0x1000_01FF   apb_sdcard (disk)      (slot 7)  >>NEW<<
//
//      Current state:
//        - Port list and structure FINAL for the board hardware + I/O-board decisions
//          (12-bit VGA, dual PS/2, SPI-NOR + microSD).
//        - Reset synchronizer + LED[0] heartbeat real. All CPUs run from the PLL-derived 20 MHz
//          clock (50 MHz input × 2 ÷ 5).
//        - Multi-core (4×) architecture with per-core 4KB I-caches and shared AHB arbiters
//          (priority: CPU0 > CPU1 > CPU2 > CPU3 for deterministic boot).
//        - SDRAM arbiter updated to handle 4-core contention (still i_ priority over d_).
//        - >>PORT-MAP RECONCILIATION<<: the apb_peripherals / sdram / new-IP instances
//          below assume the updated module interfaces for this board (12-bit VGA buses,
//          dual PS/2, SPI-NOR + microSD slots, 256 Mbit controller). Reconcile every
//          line tagged >>VERIFY<< against your actual module port lists.
//
//      Still TODO:
//        - CPU core wake-up register @ 0x1FFE_0000 (CPU0 releases CPU1-3 after boot)
//        - 256 Mbit SDRAM controller = sdram_256m16_controller (re-param of the
//          controller engine: ROW_BITS=13, COL_BITS=9, T_REFI_NS=7800).
//        - New IP: 2nd PS/2 (mouse), 12-bit VGA, apb_spi_nor, apb_sdcard.
//        - Provisioned-but-unpopulated footprints (7-seg, buzzer, IR, LCD) tied off.
//        - fpga_top.qsf I/O-board pin locations (blocked on the J4/J5 map).
//        - top_tb.sv (multi-core variant).
//
//  Date:        2026-06-04
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none
module fpga_top
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter SYS_CLK_HZ = 50_000_000,      // System clock frequency in Hz (from the on-board oscillator)
    parameter CPU_CLK_HZ = 20_000_000       // CPU clock frequency in Hz (PLL-derived: 50 MHz × 2 ÷ 5 = 20 MHz for all 4 cores)
)  (//--------------------------------------//-------------------------------------------
    // Clocks and reset                     // DescriptionS
    //--------------------------------------//-------------------------------------------
    input  wire        I_CLK,               // 50 MHz on-board oscillator
    input  wire        I_RST_N,             // Active-low reset push-button
    //--------------------------------------//-------------------------------------------
    // User LEDs / buttons                  // DescriptionS
    //--------------------------------------//-------------------------------------------
    output wire [ 3:0] O_LEDS,              // user LEDs, active-low (low = lit)
    input  wire [ 3:0] I_CKEY,              // push-buttons, active-low (low=press)
    //--------------------------------------//-------------------------------------------
    // 256 Mbit SDR SDRAM (16M x 16)        // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_SD_CLK,            // SDRAM clock
    output wire        O_SD_CKE,            // Clock enable
    output wire        O_SD_CS_N,           // Chip select (active-low)
    output wire        O_SD_RAS_N,          // Row address strobe (active-low)
    output wire        O_SD_CAS_N,          // Column address strobe (active-low)
    output wire        O_SD_WE_N,           // Write enable (active-low)
    output wire        O_SD_LDQM,           // DQ0..7  mask
    output wire        O_SD_UDQM,           // DQ8..15 mask
    output wire [ 1:0] O_SD_BS,             // Bank select
    output wire [12:0] O_SD_A,              // Row/column address (A0-A12)
    inout  wire [15:0] T_SD_DQ,             // 16-bit data bus
    //--------------------------------------//-------------------------------------------
    // 12-bit VGA (resistor ladder)         // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_VGA_HSYNC,         // Horizontal sync
    output wire        O_VGA_VSYNC,         // Vertical sync
    output wire [ 3:0] O_VGA_R,             // Red (MSB..LSB into the ladder)
    output wire [ 3:0] O_VGA_G,             // Green
    output wire [ 3:0] O_VGA_B,             // Blue
    //--------------------------------------//-------------------------------------------
    // PS/2 keyboard + mouse (5 V)          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        I_PS2_KBD_CLK,       // Keyboard clock
    input  wire        I_PS2_KBD_DATA,      // Keyboard data
    input  wire        I_PS2_MOUSE_CLK,     // Mouse clock
    input  wire        I_PS2_MOUSE_DATA,    // Mouse data
    //--------------------------------------//-------------------------------------------
    // UART                                 // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_UART_TXD,          // FPGA TX
    input  wire        I_UART_RXD,          // FPGA RX
    //--------------------------------------//-------------------------------------------
    // I2C bus 0 / bus 1                    // Descriptions
    //--------------------------------------//-------------------------------------------
    inout  wire        T_I2C0_SCL,          // Bus 0 clock
    inout  wire        T_I2C0_SDA,          // Bus 0 data
    inout  wire        T_I2C1_SCL,          // Bus 1 clock
    inout  wire        T_I2C1_SDA,          // Bus 1 data
    //--------------------------------------//-------------------------------------------
    // SPI-NOR flash  (BIOS)                // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_FLASH_CS_N,        // Chip select (active-low)
    output wire        O_FLASH_CLK,         // Serial clock
    inout  wire [ 3:0] T_FLASH_IO,          // QSPI data IO0..IO3 (IO0=MOSI,IO1=MISO)
    //--------------------------------------//-------------------------------------------
    // microSD  (disk, 4-bit SD mode)       // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_SD_CARD_CLK,       // SD clock
    inout  wire        T_SD_CARD_CMD,       // SD command line
    inout  wire [ 3:0] T_SD_CARD_DAT,       // SD data DAT0..DAT3
    input  wire        I_SD_CARD_CD,        // Card detect
    //--------------------------------------//-------------------------------------------
    // HyperRAM 4-wide (fast RAM)           // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_HR_CLK,            // HyperBus clock (single-ended, 3.0V)
    output wire        O_HR_CS_N,           // chip select (active-low)
    output wire        O_HR_RSTN,           // reset (active-low)
    inout  wire [31:0] T_HR_DQ,             // 4 lanes x8 DDR data (lockstep)
    inout  wire [ 3:0] T_HR_RWDS,           // per-lane read strobe / write mask
    output wire        O_BEEP,              // Piezo buzzer
    //--------------------------------------//-------------------------------------------
    // Infrared receiver                    // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        I_IR,                // IR receiver output
    //--------------------------------------//-------------------------------------------
    // LCD (HD44780 8-bit mode)             // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        O_LCD_RW,            // HD44780 R/W
    output wire        O_LCD_RS,            // HD44780 register select
    output wire        O_LCD_EN,            // HD44780 enable
    output wire [ 7:0] O_LCD_D              // HD44780 8-bit data
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {                      // State encoding for the shared i_/d_ to SDRAM arbiter/sequencer.
        ST_SDRAM_IDLE     = 3'd0,                   // Waiting for a request from either port
        ST_SDRAM_ISSUE_LO = 3'd1,                   // Issuing the 1st SDRAM command
        ST_SDRAM_WAIT_LO  = 3'd2,                   // Waiting for the response to the 1st SDRAM command
        ST_SDRAM_ISSUE_HI = 3'd3,                   // Issuing the 2nd SDRAM command for a 32-bit transfer
        ST_SDRAM_WAIT_HI  = 3'd4                    // Waiting for the response to the 2nd SDRAM command
    } sdram_arb_state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Resets and clock generation                  //-----------------------------------
    wire        w_pll_locked;                       // PLL Locked
    wire        w_clk_100mhz;                       // 100MHz PLL output
    wire        w_clk_50mhz;                        // 50MHz PLL output
    wire        w_clk_25mhz;                        // 25MHz CPU clock
    reg  [31:0] r_rst_n_sr_100mhz;                  // Reset shift register for 100 MHz
    reg  [31:0] r_rst_n_sr_50mhz;                   // Reset shift register for 50 MHz
    reg  [31:0] r_rst_n_sr_25mhz;                   // Reset shift register for 25 MHz
    wire        w_rst_n_100mhz;                     // Synchronized reset for 100 MHz
    wire        w_rst_n_50mhz;                      // Synchronized reset for 50 MHz
    wire        w_rst_n_25mhz;                      // Synchronized reset for 25 MHz
    reg  [24:0] r_heartbeat   = 25'd0;              // Heartbeat counter for LED blinky
    // CPU / bus control signals.                   //-----------------------------------
    wire        w_cpu_clk;                          // CPU clock (SYS_CLK/2)
    wire        w_cpu_rstn;                         // CPU reset (asynchronous, active-high)
    wire        w_periph_hsel;                      // Peripheral window select
    wire        w_i_bootrom_sel;                    // Instruction boot ROM select
    wire        w_i_sdram_req;                      // Instruction port SDRAM request
    wire        w_d_sdram_req;                      // Data port SDRAM request
    wire        w_i_HREADY;                         // Instruction port ready
    wire        w_i_win;                            // Instruction port SDRAM access window 
    wire        w_d_win;                            // Data port SDRAM access window
    wire [31:0] w_i_HRDATA_mux;                     // Instruction port HRDATA mux
    wire [31:0] w_d_HRDATA_mux;                     // Data port HRDATA mux
    wire        w_bridge_HREADY;                    // Peripheral bridge HREADY
    wire [31:0] w_bridge_HRDATA;                    // Peripheral bridge HRDATA
    // APB peripheral control signals               //-----------------------------------
    wire        w_apb_psel;                         // APB peripheral select
    wire        w_apb_penable;                      // APB peripheral enable
    wire        w_apb_pwrite;                       // APB peripheral write
    wire [31:0] w_apb_paddr;                        // APB peripheral address
    wire [31:0] w_apb_pwdata;                       // APB peripheral write data
    wire [31:0] w_apb_prdata;                       // APB peripheral read data
    wire        w_apb_pready;                       // APB peripheral ready
    wire        w_apb_pslverr;                      // APB peripheral slave error
    // CPU AHB master control signals               //-----------------------------------
    wire        w_cpu_i_HSEL;                       // CPU Instruction HSEL
    wire        w_cpu_d_HSEL;                       // CPU Data HSEL
    wire        w_cpu_i_HWRITE;                     // CPU Instruction HWRITE
    wire        w_cpu_d_HWRITE;                     // CPU Data HWRITE
    wire [ 1:0] w_cpu_i_HTRANS;                     // CPU Instruction HTRANS
    wire [ 1:0] w_cpu_d_HTRANS;                     // CPU Data HTRANS
    wire [ 2:0] w_cpu_i_HSIZE;                      // CPU Instruction HSIZE
    wire [ 2:0] w_cpu_d_HSIZE;                      // CPU Data HSIZE
    wire [ 3:0] w_cpu_i_HPROT;                      // CPU Instruction HPROT
    wire [ 3:0] w_cpu_d_HPROT;                      // CPU Data HPROT
    wire [31:0] w_cpu_i_HADDR;                      // CPU Instruction HADDR
    wire [31:0] w_cpu_d_HADDR;                      // CPU Data HADDR
    wire [31:0] w_cpu_i_HWDATA;                     // CPU Instruction HWDATA
    wire [31:0] w_cpu_d_HWDATA;                     // CPU Data HWDATA
    wire [31:0] w_cpu_i_HRDATA;                     // CPU Instruction HRDATA
    wire [31:0] w_d_HRDATA;                         // CPU Data HRDATA
    wire        w_d_HREADY;                         // CPU Data HREADY
    // SDRAM controller interface signals           //-----------------------------------
    wire        w_sdram_cmd_ready;                  // SDRAM command ready
    wire        w_sdram_rsp_valid;                  // SDRAM response valid
    wire [15:0] w_sdram_rsp_rdata;                  // SDRAM response read data
    wire        w_sdram_init_done;                  // SDRAM initialization done
    wire        w_sdram_busy;                       // SDRAM busy with a command (can't accept new commands)
    reg         r_sdram_cmd_valid = 1'b0;           // SDRAM command valid
    reg         r_sdram_cmd_write = 1'b0;           // SDRAM command write (vs. read)
    reg  [23:0] r_sdram_cmd_addr  = 24'd0;          // SDRAM command address (halfword indexed for 16-bit data bus)
    reg  [15:0] r_sdram_cmd_wdata = 16'd0;          // SDRAM command write data (halfword)
    reg  [1:0]  r_sdram_cmd_wstrb = 2'b11;          // SDRAM command write strobe (which byte lanes are valid in r_sdram_cmd_wdata; for writes only)
    reg         r_sdram_owner_is_i = 1'b0;          // Flag to track whether the current SDRAM transaction is from the i_ port (vs. d_ port)
    reg         r_sdram_xact_write = 1'b0;          // write or read flag for the current SDRAM transaction
    reg  [ 2:0] r_sdram_xact_hsize = 3'b010;        // Word Size Access
    reg  [31:0] r_sdram_xact_addr  = 32'd0;         // Full 32-bit address
    reg  [31:0] r_sdram_xact_wdata = 32'd0;         // Full 32-bit write data 
    reg  [23:0] r_sdram_cmd0_addr  = 24'd0;         // Halfword address for the 1st SDRAM command
    reg  [23:0] r_sdram_cmd1_addr  = 24'd0;         // Halfword address for the 2nd SDRAM command
    reg  [15:0] r_sdram_cmd0_wdata = 16'd0;         // Write data for the 1st SDRAM command
    reg  [15:0] r_sdram_cmd1_wdata = 16'd0;         // Write data for the 2nd SDRAM command
    reg  [ 1:0] r_sdram_cmd0_wstrb = 2'b11;         // Write strobe for the 1st SDRAM command
    reg  [ 1:0] r_sdram_cmd1_wstrb = 2'b11;         // Write strobe for the 2nd SDRAM command
    reg         r_sdram_cmd0_upper = 1'b0;          // Upper halfword flag for the 1st SDRAM command
    reg         r_sdram_cmd1_upper = 1'b1;          // Upper halfword flag for the 2nd SDRAM command
    reg         r_sdram_need_cmd1  = 1'b1;          // Flag to track whether a 2nd SDRAM command is needed
    reg  [31:0] r_sdram_read_accum = 32'd0;         // Accumulate read data from the SDRAM
    reg  [31:0] r_sdram_read_mask  = 32'hFFFF_FFFF; // Mask to apply to the accumulated SDRAM read data
    reg  [31:0] r_sdram_i_rdata    = 32'd0;         // Read data
    reg  [31:0] r_sdram_d_rdata    = 32'd0;         // Read Data
    reg         r_sdram_done_i     = 1'b0;          // Done signal for the CPU i_ port
    reg         r_sdram_done_d     = 1'b0;          // Done signal for the CPU d_ port
    sdram_arb_state_t r_sdram_state = ST_SDRAM_IDLE;// State register for the shared i_/d_ to SDRAM arbiter/sequencer.
    wire [ 7:0] w_cpu_irq;                          // CPU interrupt request lines
    wire [ 2:0] w_periph_irq;                       // {i2c1, i2c0, ps2}

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Clock/reset generation and peripheral window select.
    assign w_rst_n_100mhz = r_rst_n_sr_100mhz[31];  // Synchronized reset for the 100MHz
    assign w_rst_n_50mhz = r_rst_n_sr_50mhz[31];    // Synchronized reset for 50MHz
    assign w_rst_n_25mhz = r_rst_n_sr_25mhz[31];    // Synchronized reset for 25MHz
    //
    assign w_periph_hsel   = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:16] == 16'h1000);
    assign w_i_bootrom_sel = w_cpu_i_HSEL & (w_cpu_i_HADDR[31:12] == 20'h1FC00);
    assign w_i_sdram_req   = w_cpu_i_HSEL & w_cpu_i_HTRANS[1] & ~w_i_bootrom_sel;
    assign w_d_sdram_req   = w_cpu_d_HSEL & w_cpu_d_HTRANS[1] & ~w_periph_hsel;
    // HRDATA muxes: instruction port can see either boot ROM or SDRAM data; data port 
    // can see either peripheral bridge or SDRAM data. The winning port(s) for the SDRAM
    // access windows will see the SDRAM data and have their HREADY delayed until the 
    // SDRAM transaction completes, while the losing port(s) will see the peripheral 
    // bridge data (which is typically safe to return immediately since peripherals 
    // should be designed to respond within a single cycle, but if they don't then the 
    // CPU will just have to wait until they do).
    assign w_i_HRDATA_mux  = w_i_bootrom_sel ? w_cpu_i_HRDATA : r_sdram_i_rdata;
    assign w_d_HRDATA_mux  = w_periph_hsel   ? w_bridge_HRDATA : r_sdram_d_rdata;
    // SDRAM access windows: when a request is valid and the SDRAM is idle, the 
    // corresponding port wins access to the SDRAM. If both ports request access 
    // simultaneously, the instruction port wins (to prioritize fetches and reduce 
    // stalling of the CPU pipeline). Once a port wins, it holds the window until the 
    // transaction completes (SDRAM response valid), even if new requests arrive from 
    // either port in the meantime. The losing port(s) will see their HREADY deasserted
    // until the SDRAM is done, at which point they can contend for the next access.
    assign w_i_win = w_i_sdram_req & (r_sdram_state == ST_SDRAM_IDLE);
    assign w_d_win = w_d_sdram_req & (r_sdram_state == ST_SDRAM_IDLE) & ~w_i_sdram_req;
    // HRDATA and HREADY assignments to the CPU ports, based on the current access 
    // windows and peripheral select. If a port is in its SDRAM access window, it sees 
    // the SDRAM data and waits for the SDRAM transaction to complete (HREADY deasserted
    //  until done). If it's not in the SDRAM access window, it sees the peripheral 
    // bridge data (which should be ready immediately if the peripheral is designed well;
    // if not, the CPU will just wait).    
    assign w_d_HRDATA = w_d_HRDATA_mux;
    assign w_d_HREADY = w_periph_hsel ? w_bridge_HREADY : (~w_d_sdram_req ? 1'b1 : r_sdram_done_d);
    assign w_i_HREADY = w_i_bootrom_sel ? 1'b1 : (~w_i_sdram_req ? 1'b1 : r_sdram_done_i);
    // CPU interrupt assembly from available APB peripheral IRQ sources.
    assign w_cpu_irq = {5'd0, w_periph_irq};
    // LEDs (active-low): heartbeat + activity.
    assign O_LEDS[0] = ~r_heartbeat[24];
    assign O_LEDS[1] = ~w_cpu_i_HADDR[2];
    assign O_LEDS[2] = ~w_cpu_i_HADDR[3];
    assign O_LEDS[3] = ~w_periph_hsel;
    // Provisioned footprints: safe tie-offs until their IP exists (see TODO).
    assign O_BEEP = 1'b0;
    assign O_LCD_RW = 1'b1;
    assign O_LCD_RS = 1'b0;
    assign O_LCD_EN = 1'b0;
    assign O_LCD_D = 8'h00;
    // HyperRAM held inert until hyperram_x4_ctrl + L1 cache are instantiated.
    // (Replace with the controller; see io_board_plan.md fast-RAM block. Mapped
    //  cacheable at phys 0x0200_0000, contiguous after the 32 MB SDRAM.)
    assign O_HR_CLK   = 1'b0;             // static clock off (controller not instantiated, so no clock generated)
    assign O_HR_CS_N  = 1'b1;             // deselected
    assign O_HR_RSTN  = 1'b0;             // held in reset (no controller yet)
    assign T_HR_DQ    = 32'bz;            // tri-stated
    assign T_HR_RWDS  = 4'bz;             // tri-stated

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_clk_100mhz)
        if (!w_pll_locked) r_rst_n_sr_100mhz <= 32'd0;
        else               r_rst_n_sr_100mhz <= {r_rst_n_sr_100mhz[30:0], 1'b1};
        
    always_ff @(posedge w_clk_50mhz)
        if (!w_pll_locked) r_rst_n_sr_50mhz <= 32'd0;
        else               r_rst_n_sr_50mhz <= {r_rst_n_sr_50mhz[30:0], 1'b1};

    always_ff @(posedge w_clk_25mhz)
        if (!w_pll_locked) r_rst_n_sr_25mhz <= 32'd0;
        else               r_rst_n_sr_25mhz <= {r_rst_n_sr_25mhz[30:0], 1'b1};


    // Shared i_/d_ to SDRAM sequencer: HSIZE-aware byte/halfword/word transfers.
    // (Carried over from the rzrd top unchanged; the 24-bit halfword command address
    //  indexes the full 16M-halfword / 256 Mbit space.)
    always_ff @(posedge w_clk_25mhz) begin : SDRAM_ARB
        if (!w_rst_n_25mhz) begin                   // On reset, go to the idle state and clear all command signals and tracking flags.
            r_sdram_state      <= ST_SDRAM_IDLE;    // Reset to the idle state, where we wait for a request from either port.
            r_sdram_cmd_valid  <= 1'b0;             // Default to no command being valid.
            r_sdram_cmd_write  <= 1'b0;             // Default to read (vs. write) commands.
            r_sdram_cmd_addr   <= 24'd0;            // Command address defaults to 0 (halfword indexed for 16-bit data bus).
            r_sdram_cmd_wdata  <= 16'd0;            // Command write data defaults to 0.
            r_sdram_cmd_wstrb  <= 2'b11;            // Default to all byte lanes valid for writes (ignored for reads).
            r_sdram_owner_is_i <= 1'b0;             // Default to the i_ port as the owner (arbitrary, since there's no transaction yet).
            r_sdram_xact_write <= 1'b0;             // Default to read (vs. write)
            r_sdram_xact_hsize <= 3'b010;           // Default to word (4-byte) accesses
            r_sdram_xact_addr  <= 32'd0;            // Address defaults to 0.
            r_sdram_xact_wdata <= 32'd0;            // Write data defaults to 0.
            r_sdram_cmd0_addr  <= 24'd0;            // Default the 1st command address to 0.
            r_sdram_cmd1_addr  <= 24'd0;            // Default the 2nd command address to 0.
            r_sdram_cmd0_wdata <= 16'd0;            // Default the 1st command write data to 0.
            r_sdram_cmd1_wdata <= 16'd0;            // Default the 2nd command write data to 0.
            r_sdram_cmd0_wstrb <= 2'b11;            // Default the 1st command write strobe to all byte lanes valid.
            r_sdram_cmd1_wstrb <= 2'b11;            // Default the 2nd command write strobe to all byte lanes valid.
            r_sdram_cmd0_upper <= 1'b0;             // Default the 1st command upper flag to 0.
            r_sdram_cmd1_upper <= 1'b1;             // Default the 2nd command upper flag to 1 (for the default word access).
            r_sdram_need_cmd1  <= 1'b1;             // Default to needing a 2nd command (for the default word access).
            r_sdram_read_accum <= 32'd0;            // Clear the read data accumulator.
            r_sdram_read_mask  <= 32'hFFFF_FFFF;    // Default the read mask to all bits valid (for the default word access).
            r_sdram_i_rdata    <= 32'd0;            // Clear the i_ port read data register.
            r_sdram_d_rdata    <= 32'd0;            // Clear the d_ port read data register.
            r_sdram_done_i     <= 1'b0;             // Clear the i_ port done signal.
            r_sdram_done_d     <= 1'b0;             // Clear the d_ port done signal.
        end else begin                              // 
            r_sdram_cmd_valid <= 1'b0;              //
            r_sdram_done_i    <= 1'b0;              // No instruction transaction done 
            r_sdram_done_d    <= 1'b0;              // No data transaction done

            unique case (r_sdram_state)
                ST_SDRAM_IDLE: begin
                    if (w_i_win || w_d_win) begin
                        logic [31:0] v_addr;
                        logic [31:0] v_wdata;
                        logic [2:0]  v_hsize;
                        logic [23:0] v_word_base_half;
                        logic [1:0]  v_byte_lane;
                        logic [7:0]  v_byte_data;

                        r_sdram_owner_is_i <= w_i_win;
                        r_sdram_xact_write <= w_i_win ? w_cpu_i_HWRITE : w_cpu_d_HWRITE;
                        r_sdram_xact_hsize <= w_i_win ? w_cpu_i_HSIZE  : w_cpu_d_HSIZE;
                        r_sdram_xact_addr  <= w_i_win ? w_cpu_i_HADDR  : w_cpu_d_HADDR;
                        r_sdram_xact_wdata <= w_i_win ? w_cpu_i_HWDATA : w_cpu_d_HWDATA;

                        r_sdram_read_accum <= 32'd0;
                        r_sdram_read_mask  <= 32'hFFFF_FFFF;

                        v_addr           = w_i_win ? w_cpu_i_HADDR  : w_cpu_d_HADDR;
                        v_wdata          = w_i_win ? w_cpu_i_HWDATA : w_cpu_d_HWDATA;
                        v_hsize          = w_i_win ? w_cpu_i_HSIZE  : w_cpu_d_HSIZE;
                        v_word_base_half = {v_addr[24:2], 1'b0};
                        v_byte_lane      = v_addr[1:0];
                        v_byte_data      = v_wdata[(8*v_byte_lane) +: 8];

                        // Defaults for 32-bit word transfer (2x16-bit SDRAM commands).
                        r_sdram_cmd0_addr  <= v_word_base_half;
                        r_sdram_cmd0_wdata <= v_wdata[15:0];
                        r_sdram_cmd0_wstrb <= 2'b11;
                        r_sdram_cmd0_upper <= 1'b0;
                        r_sdram_cmd1_addr  <= v_word_base_half + 24'd1;
                        r_sdram_cmd1_wdata <= v_wdata[31:16];
                        r_sdram_cmd1_wstrb <= 2'b11;
                        r_sdram_cmd1_upper <= 1'b1;
                        r_sdram_need_cmd1  <= 1'b1;

                        unique case (v_hsize)
                            3'b000: begin
                                // Byte access -> one SDRAM halfword command w/ lane strobes.
                                r_sdram_cmd0_addr  <= v_addr[24:1];
                                r_sdram_cmd0_wstrb <= v_addr[0] ? 2'b10 : 2'b01;
                                r_sdram_cmd0_wdata <= v_addr[0] ? {v_byte_data, 8'h00}
                                                               : {8'h00, v_byte_data};
                                r_sdram_cmd0_upper <= v_addr[1];
                                r_sdram_need_cmd1  <= 1'b0;
                                r_sdram_read_mask  <= (32'h0000_00FF << (8*v_byte_lane));
                            end
                            3'b001: begin
                                // Halfword access -> one SDRAM halfword command.
                                r_sdram_cmd0_addr  <= v_addr[24:1];
                                r_sdram_cmd0_wdata <= v_addr[1] ? v_wdata[31:16] : v_wdata[15:0];
                                r_sdram_cmd0_wstrb <= 2'b11;
                                r_sdram_cmd0_upper <= v_addr[1];
                                r_sdram_need_cmd1  <= 1'b0;
                                r_sdram_read_mask  <= v_addr[1] ? 32'hFFFF_0000 : 32'h0000_FFFF;
                            end
                            default: begin
                                // Word access -> two halfword commands.
                                r_sdram_read_mask  <= 32'hFFFF_FFFF;
                            end
                        endcase

                        r_sdram_state <= ST_SDRAM_ISSUE_LO;
                    end
                end
                ST_SDRAM_ISSUE_LO: begin
                    if (w_sdram_cmd_ready) begin
                        r_sdram_cmd_valid <= 1'b1;
                        r_sdram_cmd_write <= r_sdram_xact_write;
                        r_sdram_cmd_addr  <= r_sdram_cmd0_addr;
                        r_sdram_cmd_wdata <= r_sdram_cmd0_wdata;
                        r_sdram_cmd_wstrb <= r_sdram_cmd0_wstrb;
                        r_sdram_state     <= ST_SDRAM_WAIT_LO;
                    end
                end
                ST_SDRAM_WAIT_LO: begin
                    if (w_sdram_rsp_valid) begin
                        if (!r_sdram_xact_write) begin
                            if (r_sdram_cmd0_upper) r_sdram_read_accum[31:16] <= w_sdram_rsp_rdata;
                            else                    r_sdram_read_accum[15:0]  <= w_sdram_rsp_rdata;
                        end

                        if (r_sdram_need_cmd1) begin
                            r_sdram_state <= ST_SDRAM_ISSUE_HI;
                        end
                        else begin
                            logic [31:0] v_read_data;
                            v_read_data = 32'd0;
                            if (!r_sdram_xact_write) begin
                                if (r_sdram_cmd0_upper) v_read_data[31:16] = w_sdram_rsp_rdata;
                                else                    v_read_data[15:0]  = w_sdram_rsp_rdata;
                                if (r_sdram_owner_is_i) r_sdram_i_rdata <= (v_read_data & r_sdram_read_mask);
                                else                    r_sdram_d_rdata <= (v_read_data & r_sdram_read_mask);
                            end
                            if (r_sdram_owner_is_i) r_sdram_done_i <= 1'b1;
                            else                    r_sdram_done_d <= 1'b1;
                            r_sdram_state <= ST_SDRAM_IDLE;
                        end
                    end
                end
                ST_SDRAM_ISSUE_HI: begin
                    if (w_sdram_cmd_ready) begin
                        r_sdram_cmd_valid <= 1'b1;
                        r_sdram_cmd_write <= r_sdram_xact_write;
                        r_sdram_cmd_addr  <= r_sdram_cmd1_addr;
                        r_sdram_cmd_wdata <= r_sdram_cmd1_wdata;
                        r_sdram_cmd_wstrb <= r_sdram_cmd1_wstrb;
                        r_sdram_state     <= ST_SDRAM_WAIT_HI;
                    end
                end
                ST_SDRAM_WAIT_HI: begin
                    if (w_sdram_rsp_valid) begin
                        if (!r_sdram_xact_write) begin
                            logic [31:0] v_read_data;
                            v_read_data = r_sdram_read_accum;
                            if (r_sdram_cmd1_upper) v_read_data[31:16] = w_sdram_rsp_rdata;
                            else                    v_read_data[15:0]  = w_sdram_rsp_rdata;
                            if (r_sdram_owner_is_i) r_sdram_i_rdata <= (v_read_data & r_sdram_read_mask);
                            else                    r_sdram_d_rdata <= (v_read_data & r_sdram_read_mask);
                        end
                        if (r_sdram_owner_is_i) r_sdram_done_i <= 1'b1;
                        else                    r_sdram_done_d <= 1'b1;
                        r_sdram_state <= ST_SDRAM_IDLE;
                    end
                end
                default: r_sdram_state <= ST_SDRAM_IDLE;
            endcase
        end
    end : SDRAM_ARB

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    sys_pll u_sys_pll                          //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Inputs                       // Size & Descriptions
        //-------------------------------------//----------------------------------------
	    .areset          ( I_RST_N          ), // [ 1] PLL reset (active-high)
	    .inclk0          ( I_CLK            ), // [ 1] PLL input clock (50 MHz from the board oscillator)
        //-------------------------------------//----------------------------------------
        // Global Outputs                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
	    .c0              ( w_clk_100mhz     ), // [ 1] PLL output clock 0
	    .c1              ( w_clk_50mhz      ), // [ 1] PLL output clock 1
	    .c2              ( w_clk_25mhz      ), // [ 1] PLL output clock 2
	    .locked          ( w_pll_locked     ));// [ 1] PLL locked indicator

    mips32_1x4                                 //----------------------------------------
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .ADDR_BITS       ( 32               ), // Address width of AHB interfaces
        .DATA_BITS       ( 32               ), // Data width of AHB interfaces
        .NUM_CORES       ( 4                )) // Number of CPU cores (quad-core)
    u_cpu                                      //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .clk             ( w_clk_25mhz      ), // [ 1] Unified CPU clock (20 MHz)
        .rstn            ( w_rst_n_25mhz    ), // [ 1] Active-low reset (for all 4 cores)
        //-------------------------------------//----------------------------------------
        // AHB instruction bus (i_* port)      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_HSEL          ( w_cpu_i_HSEL     ), // [ 1] HSEL for I-bus arbiter output
        .i_HWRITE        ( w_cpu_i_HWRITE   ), // [ 1] HWRITE from I-bus arbiter
        .i_HTRANS        ( w_cpu_i_HTRANS   ), // [ 2] HTRANS from I-bus arbiter
        .i_HSIZE         ( w_cpu_i_HSIZE    ), // [ 3] HSIZE from I-bus arbiter
        .i_HPROT         ( w_cpu_i_HPROT    ), // [ 4] HPROT from I-bus arbiter
        .i_HADDR         ( w_cpu_i_HADDR    ), // [32] HADDR from I-bus arbiter
        .i_HWDATA        ( w_cpu_i_HWDATA   ), // [32] HWDATA from I-bus arbiter
        .i_HRDATA        ( w_i_HRDATA_mux   ), // [32] HRDATA to I-bus arbiter
        .i_HREADY        ( w_i_HREADY       ), // [ 1] HREADY to I-bus arbiter
        //-------------------------------------//----------------------------------------
        // AHB data bus (d_* port)             // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .d_HSEL          ( w_cpu_d_HSEL     ), // [ 1] HSEL for D-bus arbiter output
        .d_HWRITE        ( w_cpu_d_HWRITE   ), // [ 1] HWRITE from D-bus arbiter
        .d_HTRANS        ( w_cpu_d_HTRANS   ), // [ 2] HTRANS from D-bus arbiter
        .d_HSIZE         ( w_cpu_d_HSIZE    ), // [ 3] HSIZE from D-bus arbiter
        .d_HPROT         ( w_cpu_d_HPROT    ), // [ 4] HPROT from D-bus arbiter
        .d_HADDR         ( w_cpu_d_HADDR    ), // [32] HADDR from D-bus arbiter
        .d_HWDATA        ( w_cpu_d_HWDATA   ), // [32] HWDATA from D-bus arbiter
        .d_HRDATA        ( w_d_HRDATA       ), // [32] HRDATA to D-bus arbiter
        .d_HREADY        ( w_d_HREADY       ), // [ 1] HREADY to D-bus arbiter
        //-------------------------------------//----------------------------------------
        // Interrupts                          // Size & Descriptions
        // ------------------------------------//----------------------------------------
        .hw_irq          ( w_cpu_irq[5:0]   ));// [ 6] Broadcast to all 4 cores

    boot_rom_ahb                               //----------------------------------------
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .HEX_FILE        ("../../../../iadtm_ip/units/cpu/mips32_1x4/hdl/boot_rom.hex"))
    u_boot_rom                                 //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .clk             ( w_clk_25mhz      ), // [ 1] Clock
        .rstn            ( w_rst_n_25mhz    ), // [ 1] Active-low reset
        //-------------------------------------//----------------------------------------
        // AHB slave interface                 // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .HSEL            ( w_i_bootrom_sel  ), // [ 1] Boot ROM select
        .HWRITE          ( w_cpu_i_HWRITE   ), // [ 1] Write enable (ignored by ROM)
        .HTRANS          ( w_cpu_i_HTRANS   ), // [ 2] Transfer type
        .HSIZE           ( w_cpu_i_HSIZE    ), // [ 3] Transfer size
        .HADDR           ( w_cpu_i_HADDR    ), // [32] Address from CPU i_ port
        .HWDATA          ( w_cpu_i_HWDATA   ), // [32] Write data (ignored by ROM)
        .HRDATA          ( w_cpu_i_HRDATA   ), // [32] Read data to CPU i_ port
        .HREADY          (                  ));// [ 1] Always-ready output (unused)

    ahb_to_apb_bridge                          //----------------------------------------
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .ADDR_BITS       ( 32               ), // Address width of the AHB master interface (CPU d_ port)
        .DATA_BITS       ( 32               )) // Data width of the AHB master interface (CPU d_ port) and APB slave interface (to APB bridge)
    u_d_bridge                                 //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .clk             ( w_clk_25mhz      ), // [ 1] Bridge clock (CPU clock domain)
        .rstn            ( w_rst_n_25mhz    ), // [ 1] Active-high reset
        //-------------------------------------//----------------------------------------
        // AHB master interface (CPU d_ port)  // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .HSEL            ( w_periph_hsel    ), // [ 1] HSEL for accesses to the peripheral bridge (address decoded from CPU d_ port)
        .HWRITE          ( w_cpu_d_HWRITE   ), // [ 1] HWRITE from CPU d_ port
        .HTRANS          ( w_cpu_d_HTRANS   ), // [ 2] HTRANS from CPU d_ port
        .HSIZE           ( w_cpu_d_HSIZE    ), // [ 3] HSIZE from CPU d_ port
        .HADDR           ( w_cpu_d_HADDR    ), // [32] HADDR from CPU d_ port
        .HWDATA          ( w_cpu_d_HWDATA   ), // [32] HWDATA from CPU d_ port
        .HRDATA          ( w_bridge_HRDATA  ), // [32] HRDATA to CPU d_ port (from APB bridge)
        .HREADY          ( w_bridge_HREADY  ), // [ 1] HREADY to CPU d_ port (from APB bridge, after muxing with SDRAM done signal)
        .PSEL            ( w_apb_psel       ), // [ 1] APB peripheral select (to APB bridge)
        .PENABLE         ( w_apb_penable    ), // [ 1] APB enable (high during the access, after the address and write signal are set; to APB bridge)
        .PWRITE          ( w_apb_pwrite     ), // [ 1] APB write signal (1 for write, 0 for read; to APB bridge)
        .PADDR           ( w_apb_paddr      ), // [ 8] APB address (256 bytes of peripheral address space; upper bits are ignored; to APB bridge)
        .PWDATA          ( w_apb_pwdata     ), // [32] APB write data (to APB bridge)
        .PRDATA          ( w_apb_prdata     ), // [32] APB read data (from APB bridge)
        .PREADY          ( w_apb_pready     ), // [ 1] APB ready signal (from APB bridge)
        .PSLVERR         ( w_apb_pslverr    ));// [ 1] APB slave error signal (from APB bridge)

    // APB peripheral cluster. >>VERIFY<< this matches your UPDATED apb_peripherals for
    // this board: 12-bit VGA buses, DUAL PS/2 (kbd + mouse), and the SPI-NOR + microSD
    // slots. (The rzrd version had 3-bit VGA, single PS/2, and no flash/SD slots.)
    apb_peripherals u_apb_peripherals          //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global signals                      // Size & Description(s)
        //-------------------------------------//----------------------------------------
        .i_clk           ( w_clk_25mhz      ), // [ 1] APB clock
        .i_rstn          ( w_rst_n_25mhz    ), // [ 1] Active-high reset
        //-------------------------------------//---------------------------------------
        // APB slave interface                 // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_apb_psel      ( w_apb_psel       ), // [ 1] APB peripheral select
        .i_apb_penable   ( w_apb_penable    ), // [ 1] APB enable (high during the access, after the address and write signal are set)
        .i_apb_pwrite    ( w_apb_pwrite     ), // [ 1] APB write signal (1 for write, 0 for read)
        .i_apb_paddr     ( w_apb_paddr      ), // [ 8] APB address (256 bytes of peripheral address space; upper bits are ignored)
        .i_apb_pwdata    ( w_apb_pwdata     ), // [32] APB write data
        .o_apb_prdata    ( w_apb_prdata     ), // [32] APB read data
        .o_apb_pready    ( w_apb_pready     ), // [ 1] APB ready signal
        .o_apb_pslverr   ( w_apb_pslverr    ), // [ 1] APB slave error signal
        //-------------------------------------//---------------------------------------
        // PS/2 keyboard + mouse               // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_ps2_kbd_clk   ( I_PS2_KBD_CLK    ), // [ 1] Keyboard clock (bidir, BSS138 to 5V)
        .i_ps2_kbd_dat   ( I_PS2_KBD_DATA   ), // [ 1] Keyboard data
        .i_ps2_mse_clk   ( I_PS2_MOUSE_CLK  ), // [ 1] Mouse clock
        .i_ps2_mse_dat   ( I_PS2_MOUSE_DATA ), // [ 1] Mouse data
        //-------------------------------------//---------------------------------------
        // UART                                // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_uart_rxd      ( I_UART_RXD       ), // [ 1] FPGA RX
        .o_uart_txd      ( O_UART_TXD       ), // [ 1] FPGA TX
        //-------------------------------------//---------------------------------------
        // I2C bus 0 / bus 1                   // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .t_i2c0_scl      ( T_I2C0_SCL       ), // [ 1] Bus 0 clock (open-drain)
        .t_i2c0_sda      ( T_I2C0_SDA       ), // [ 1] Bus 0 data
        .t_i2c1_scl      ( T_I2C1_SCL       ), // [ 1] Bus 1 clock
        .t_i2c1_sda      ( T_I2C1_SDA       ), // [ 1] Bus 1 data
        //-------------------------------------//---------------------------------------
        // 12-bit VGA                          // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_vga_hsync     ( O_VGA_HSYNC      ), // [ 1] Horizontal sync
        .o_vga_vsync     ( O_VGA_VSYNC      ), // [ 1] Vertical sync
        .o_vga_r         ( O_VGA_R          ), // [ 4] Red   (MSB..LSB into the ladder)
        .o_vga_g         ( O_VGA_G          ), // [ 4] Green (MSB..LSB into the ladder)
        .o_vga_b         ( O_VGA_B          ), // [ 4] Blue  (MSB..LSB into the ladder)
        //-------------------------------------//---------------------------------------
        // SDRAM/APB bridge pins (unused here; dedicated SDRAM controller drives board pins)
        //-------------------------------------//---------------------------------------
        .o_sd_clk        (                  ), // [ 1]
        .o_sd_cke        (                  ), // [ 1]
        .o_sd_cs_n       (                  ), // [ 1]
        .o_sd_ras_n      (                  ), // [ 1]
        .o_sd_cas_n      (                  ), // [ 1]
        .o_sd_we_n       (                  ), // [ 1]
        .o_sd_ldqm       (                  ), // [ 1]
        .o_sd_udqm       (                  ), // [ 1]
        .o_sd_bs         (                  ), // [ 2]
        .o_sd_a          (                  ), // [12]
        .io_sd_dq        (                  ), // [16]
        //-------------------------------------//---------------------------------------
        // Interrupts                          // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_irq           ( w_periph_irq     ));// [ 3] Peripheral interrupt requests

    // 256 Mbit SDR SDRAM controller. >>VERIFY<< this is the 256Mb re-param of the
    // controller engine (ROW_BITS=13, COL_BITS=9, T_REFI_NS=7800); same cmd/rsp
    // interface as sdram_hy57v641620_controller. sd_a is 13-bit here.
    sdram_256m16_controller                    //----------------------------------------
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .CLK_HZ          ( 25_000_000       )) // Controller clock frequency in Hz (for timing calculations; the actual clock signal is provided by the u_sdram_controller port mapping below, and should be a clean 25 MHz clock from a PLL ideally)
    u_sdram_controller                         //---------------------------------------
    (   //-------------------------------------//---------------------------------------
        // Global signals                      // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_clk           ( w_clk_25mhz      ), // [ 1] Controller clock (25 MHz)
        .i_rstn          ( w_rst_n_25mhz    ), // [ 1] Active-high reset
        //-------------------------------------//---------------------------------------
        // Command interface                   // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_cmd_valid     ( r_sdram_cmd_valid), // [ 1] Command valid strobe (1 cycle)
        .i_cmd_write     ( r_sdram_cmd_write), // [ 1] Command type: 1=write, 0=read
        .i_cmd_addr      ( r_sdram_cmd_addr ), // [24] Halfword-aligned SDRAM address (A0=0 for word, A0=1 for upper half)
        .i_cmd_wdata     ( r_sdram_cmd_wdata), // [16] Write data (for write commands)
        .i_cmd_wstrb     ( r_sdram_cmd_wstrb), // [ 2] Write strobe (for write commands; bit 0 = lower half, bit 1 = upper half)
        .o_cmd_ready     ( w_sdram_cmd_ready), // [ 1] Command ready / accept (1 cycle)
        .o_rsp_valid     ( w_sdram_rsp_valid), // [ 1] Response valid strobe (1 cycle)
        .o_rsp_rdata     ( w_sdram_rsp_rdata), // [16] Read data (for read commands)
        .o_init_done     ( w_sdram_init_done), // [ 1] Initialization done (controller ready)
        .o_busy          ( w_sdram_busy     ), // [ 1] Busy flag (controller is processing a command)
        //-------------------------------------//---------------------------------------
        // SDRAM interface                     // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .o_sd_clk        ( O_SD_CLK         ), // [ 1] SDRAM clock (connect to board pin; SDRAM receives this directly, so no phase shift here)
        .o_sd_cke        ( O_SD_CKE         ), // [ 1] SDRAM clock enable
        .o_sd_cs_n       ( O_SD_CS_N        ), // [ 1] SDRAM chip select (active-low)
        .o_sd_ras_n      ( O_SD_RAS_N       ), // [ 1] SDRAM row address strobe (active-low)
        .o_sd_cas_n      ( O_SD_CAS_N       ), // [ 1] SDRAM column address strobe (active-low)
        .o_sd_we_n       ( O_SD_WE_N        ), // [ 1] SDRAM write enable (active-low)
        .o_sd_ldqm       ( O_SD_LDQM        ), // [ 1] SDRAM DQ0..7 mask (active-high)
        .o_sd_udqm       ( O_SD_UDQM        ), // [ 1] SDRAM DQ8..15 mask (active-high)
        .o_sd_bs         ( O_SD_BS          ), // [ 2] SDRAM bank select
        .o_sd_a          ( O_SD_A           ), // [13] SDRAM address bus (A0-A12)
        .t_sd_dq         ( T_SD_DQ          ));// [16] SDRAM data bus (DQ0-DQ15, bidirectional)

endmodule : fpga_top
`default_nettype wire
