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
//      Top-level wrapper for the custom MIPS (mips32_1) SoC on the EP4CGX150 GX
//      core board with the custom I/O daughterboard. Ported from the rzrd EP4CE6
//      bring-up top (same SoC); the deltas are the larger core board's 256 Mbit
//      SDRAM, a 12-bit resistor-ladder VGA, dual PS/2 (keyboard + mouse), and the
//      new SPI-NOR (BIOS) + microSD (disk) memory tier.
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
//        - Reset synchronizer + LED[0] heartbeat real. CPU runs from the 50 MHz pin
//          divided by 2 (25 MHz) -- a PLL is the intended upgrade (see TODO).
//        - SDRAM arbiter (i_ priority over d_; HSIZE-aware halfword splitting) carried
//          over verbatim; addresses index the 32 MB / 16M-halfword 256 Mbit space.
//        - >>PORT-MAP RECONCILIATION<<: the apb_peripherals / sdram / new-IP instances
//          below assume the updated module interfaces for this board (12-bit VGA buses,
//          dual PS/2, SPI-NOR + microSD slots, 256 Mbit controller). Reconcile every
//          line tagged >>VERIFY<< against your actual module port lists.
//
//      Still TODO:
//        - PLL megafunction (replace the /2 clock divider).
//        - 256 Mbit SDRAM controller = sdram_256m16_controller (re-param of the
//          controller engine: ROW_BITS=13, COL_BITS=9, T_REFI_NS=7800).
//        - New IP: 2nd PS/2 (mouse), 12-bit VGA, apb_spi_nor, apb_sdcard.
//        - Provisioned-but-unpopulated footprints (7-seg, buzzer, IR, LCD) tied off.
//        - fpga_top.qsf I/O-board pin locations (blocked on the J4/J5 map).
//        - top_tb.sv.
//
//  Date:        2026-06-04
//---------------------------------------------------------------------------------------
`default_nettype none
module fpga_top (
    //---------------------------------//------------------------------------------------
    // Clocks and reset                // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    input  wire         clk,           // 50 MHz on-board oscillator (Y1)      | core B14
    input  wire         rst_n,         // Active-low reset push-button (KEY0)  | core AD23

    //---------------------------------//------------------------------------------------
    // User LEDs / buttons             // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    output wire [ 3:0]  leds,          // user LEDs, active-low (low = lit)    | [1:0] core, [3:2] I/O
    input  wire [ 3:0]  ckey,          // push-buttons, active-low (low=press) | I/O board

    //---------------------------------//------------------------------------------------
    // 256 Mbit SDR SDRAM (16M x 16)   // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    output wire         sd_clk,        // SDRAM clock                          | core (bank 6)
    output wire         sd_cke,        // Clock enable
    output wire         sd_cs_n,       // Chip select (active-low)
    output wire         sd_ras_n,      // Row address strobe (active-low)
    output wire         sd_cas_n,      // Column address strobe (active-low)
    output wire         sd_we_n,       // Write enable (active-low)
    output wire         sd_ldqm,       // DQ0..7  mask
    output wire         sd_udqm,       // DQ8..15 mask
    output wire [ 1:0]  sd_bs,         // Bank select
    output wire [12:0]  sd_a,          // Row/column address (A0-A12)
    inout  wire [15:0]  sd_dq,         // 16-bit data bus

    //---------------------------------//------------------------------------------------
    // 12-bit VGA (resistor ladder)    // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    output wire         vga_hsync,     // Horizontal sync                      | I/O board
    output wire         vga_vsync,     // Vertical sync
    output wire [ 3:0]  vga_r,         // Red   (MSB..LSB into the ladder)
    output wire [ 3:0]  vga_g,         // Green
    output wire [ 3:0]  vga_b,         // Blue

    //---------------------------------//------------------------------------------------
    // PS/2 keyboard + mouse (5 V)     // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    inout  wire         ps2_kbd_clk,   // Keyboard clock (bidir, BSS138 to 5V) | I/O board
    inout  wire         ps2_kbd_data,  // Keyboard data
    inout  wire         ps2_mouse_clk, // Mouse clock
    inout  wire         ps2_mouse_data,// Mouse data

    //---------------------------------//------------------------------------------------
    // UART                            // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    output wire         uart_txd,      // FPGA TX                              | I/O board
    input  wire         uart_rxd,      // FPGA RX

    //---------------------------------//------------------------------------------------
    // I2C bus 0 / bus 1               // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    inout  wire         i2c0_scl,      // Bus 0 clock (open-drain)             | I/O board
    inout  wire         i2c0_sda,      // Bus 0 data
    inout  wire         i2c1_scl,      // Bus 1 clock
    inout  wire         i2c1_sda,      // Bus 1 data

    //---------------------------------//------------------------------------------------
    // SPI-NOR flash  (BIOS)           // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    output wire         flash_cs_n,    // Chip select (active-low)             | I/O board
    output wire         flash_clk,     // Serial clock
    inout  wire [ 3:0]  T_FLASH_IO,    // QSPI data IO0..IO3 (IO0=MOSI,IO1=MISO)

    //---------------------------------//------------------------------------------------
    // microSD  (disk, 4-bit SD mode)  // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    output wire         O_SDCARD_CLK,  // SD clock                             | I/O board
    inout  wire         sdcard_cmd,    // SD command line
    inout  wire [ 3:0]  sdcard_dat,    // SD data DAT0..DAT3
    input  wire         sdcard_cd,     // Card detect

    //---------------------------------//------------------------------------------------
    // HyperRAM 4-wide (fast RAM)      // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    output wire         hr_clk,        // HyperBus clock (single-ended, 3.0V)  | I/O board (J5)
    output wire         hr_cs_n,       // chip select (active-low)
    output wire         hr_rstn,       // reset (active-low)
    inout  wire [31:0]  hr_dq,         // 4 lanes x8 DDR data (lockstep)
    inout  wire [ 3:0]  hr_rwds,       // per-lane read strobe / write mask

    //---------------------------------//------------------------------------------------
    // Provisioned footprints          // Description(s)                       | Board
    //---------------------------------//------------------------------------------------
    output wire [ 3:0]  seg7_dig,      // 7-seg digit select (multiplex)       | I/O board
    output wire [ 7:0]  seg7_seg,      // 7-seg segments a..g + dp
    output wire         beep,          // Piezo buzzer
    //
    input  wire         ir,            // IR receiver output
    //
    output wire         O_LCD_RW,        // HD44780 R/W
    output wire         O_LCD_RS,        // HD44780 register select
    output wire         lcd_en,        // HD44780 enable
    output wire [ 7:0]  lcd_d          // HD44780 8-bit data
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg         r_cpu_clk_div = 1'b0;
    reg  [1:0]  r_rst_n_sync  = 2'b00;
    reg  [24:0] r_heartbeat   = 25'd0;

    wire        w_cpu_clk;
    wire        w_cpu_rstn;
    wire        w_periph_hsel;
    wire        w_i_bootrom_sel;
    wire        w_i_sdram_req;
    wire        w_d_sdram_req;
    wire        w_i_HREADY;
    wire        w_i_win;
    wire        w_d_win;
    wire [31:0] w_i_HRDATA_mux;
    wire [31:0] w_d_HRDATA_mux;
    wire        w_bridge_HREADY;
    wire [31:0] w_bridge_HRDATA;

    wire        w_apb_psel;
    wire        w_apb_penable;
    wire        w_apb_pwrite;
    wire [31:0] w_apb_paddr;
    wire [31:0] w_apb_pwdata;
    wire [31:0] w_apb_prdata;
    wire        w_apb_pready;
    wire        w_apb_pslverr;

    wire        w_cpu_i_HSEL;
    wire        w_cpu_d_HSEL;
    wire        w_cpu_i_HWRITE;
    wire        w_cpu_d_HWRITE;
    wire [ 1:0] w_cpu_i_HTRANS;
    wire [ 1:0] w_cpu_d_HTRANS;
    wire [ 2:0] w_cpu_i_HSIZE;
    wire [ 2:0] w_cpu_d_HSIZE;
    wire [ 3:0] w_cpu_i_HPROT;
    wire [ 3:0] w_cpu_d_HPROT;
    wire [31:0] w_cpu_i_HADDR;
    wire [31:0] w_cpu_d_HADDR;
    wire [31:0] w_cpu_i_HWDATA;
    wire [31:0] w_cpu_d_HWDATA;
    wire [31:0] w_cpu_i_HRDATA;
    wire [31:0] w_d_HRDATA;
    wire        w_d_HREADY;

    wire        w_sdram_cmd_ready;
    wire        w_sdram_rsp_valid;
    wire [15:0] w_sdram_rsp_rdata;
    wire        w_sdram_init_done;
    wire        w_sdram_busy;

    reg         r_sdram_cmd_valid = 1'b0;
    reg         r_sdram_cmd_write = 1'b0;
    reg  [23:0] r_sdram_cmd_addr  = 24'd0;
    reg  [15:0] r_sdram_cmd_wdata = 16'd0;
    reg  [1:0]  r_sdram_cmd_wstrb = 2'b11;

    reg         r_sdram_owner_is_i = 1'b0;
    reg         r_sdram_xact_write = 1'b0;
    reg  [ 2:0] r_sdram_xact_hsize = 3'b010;
    reg  [31:0] r_sdram_xact_addr  = 32'd0;
    reg  [31:0] r_sdram_xact_wdata = 32'd0;
    reg  [23:0] r_sdram_cmd0_addr  = 24'd0;
    reg  [23:0] r_sdram_cmd1_addr  = 24'd0;
    reg  [15:0] r_sdram_cmd0_wdata = 16'd0;
    reg  [15:0] r_sdram_cmd1_wdata = 16'd0;
    reg  [ 1:0] r_sdram_cmd0_wstrb = 2'b11;
    reg  [ 1:0] r_sdram_cmd1_wstrb = 2'b11;
    reg         r_sdram_cmd0_upper = 1'b0;
    reg         r_sdram_cmd1_upper = 1'b1;
    reg         r_sdram_need_cmd1  = 1'b1;
    reg  [31:0] r_sdram_read_accum = 32'd0;
    reg  [31:0] r_sdram_read_mask  = 32'hFFFF_FFFF;
    reg  [31:0] r_sdram_i_rdata    = 32'd0;
    reg  [31:0] r_sdram_d_rdata    = 32'd0;
    reg         r_sdram_done_i     = 1'b0;
    reg         r_sdram_done_d     = 1'b0;

    typedef enum logic [2:0] {
        ST_SDRAM_IDLE     = 3'd0,
        ST_SDRAM_ISSUE_LO = 3'd1,
        ST_SDRAM_WAIT_LO  = 3'd2,
        ST_SDRAM_ISSUE_HI = 3'd3,
        ST_SDRAM_WAIT_HI  = 3'd4
    } sdram_arb_state_t;

    sdram_arb_state_t r_sdram_state = ST_SDRAM_IDLE;

    wire [ 7:0] w_cpu_irq;
    wire [ 4:0] w_periph_irq;        // [0]kbd [1]i2c0 [2]i2c1 [3]mouse [4]uart/etc.

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Clock/reset generation and peripheral window select.
    assign w_cpu_clk       = r_cpu_clk_div;
    assign w_cpu_rstn      = r_rst_n_sync[1];
    assign w_periph_hsel   = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:16] == 16'h1000);
    assign w_i_bootrom_sel = w_cpu_i_HSEL & (w_cpu_i_HADDR[31:12] == 20'h1FC00);
    assign w_i_sdram_req   = w_cpu_i_HSEL & w_cpu_i_HTRANS[1] & ~w_i_bootrom_sel;
    assign w_d_sdram_req   = w_cpu_d_HSEL & w_cpu_d_HTRANS[1] & ~w_periph_hsel;

    assign w_i_HRDATA_mux  = w_i_bootrom_sel ? w_cpu_i_HRDATA : r_sdram_i_rdata;
    assign w_d_HRDATA_mux  = w_periph_hsel   ? w_bridge_HRDATA : r_sdram_d_rdata;

    assign w_i_win = w_i_sdram_req & (r_sdram_state == ST_SDRAM_IDLE);
    assign w_d_win = w_d_sdram_req & (r_sdram_state == ST_SDRAM_IDLE) & ~w_i_sdram_req;

    // d_/i_ port HRDATA / HREADY muxes.
    assign w_d_HRDATA = w_d_HRDATA_mux;
    assign w_d_HREADY = w_periph_hsel ? w_bridge_HREADY
                                      : (~w_d_sdram_req ? 1'b1 : r_sdram_done_d);
    assign w_i_HREADY = w_i_bootrom_sel ? 1'b1
                                        : (~w_i_sdram_req ? 1'b1 : r_sdram_done_i);

    // CPU interrupt assembly: HW0=kbd, HW1=i2c0, HW2=i2c1, HW3=mouse, HW4=uart.
    assign w_cpu_irq = {3'd0, w_periph_irq};

    // LEDs (active-low): heartbeat + activity.
    assign leds[0] = ~r_heartbeat[24];
    assign leds[1] = ~w_cpu_i_HADDR[2];
    assign leds[2] = ~w_cpu_i_HADDR[3];
    assign leds[3] = ~w_periph_hsel;

    // Provisioned footprints: safe tie-offs until their IP exists (see TODO).
    assign beep     = 1'b0;
    assign seg7_dig = 4'hF;            // all digits off (active-low select assumed)
    assign seg7_seg = 8'hFF;
    assign O_LCD_RW   = 1'b1;
    assign O_LCD_RS   = 1'b0;
    assign lcd_en   = 1'b0;
    assign lcd_d    = 8'h00;

    // HyperRAM held inert until hyperram_x4_ctrl + L1 cache are instantiated.
    // (Replace with the controller; see io_board_plan.md fast-RAM block. Mapped
    //  cacheable at phys 0x0200_0000, contiguous after the 32 MB SDRAM.)
    assign hr_clk   = 1'b0;
    assign hr_cs_n  = 1'b1;            // deselected
    assign hr_rstn  = 1'b0;            // held in reset (no controller yet)
    assign hr_dq    = 32'bz;          // tri-stated
    assign hr_rwds  = 4'bz;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Divide the 50 MHz board clock to 25 MHz (CPU + SDRAM + 25 MHz VGA pixel clock).
    // >>TODO<< replace with a PLL (clean 25.175 MHz pixel clock + SDRAM phase shift).
    always_ff @(posedge clk or negedge rst_n) begin : CPU_CLK_DIVIDER
        if (!rst_n) r_cpu_clk_div <= 1'b0;
        else        r_cpu_clk_div <= ~r_cpu_clk_div;
    end : CPU_CLK_DIVIDER

    always_ff @(posedge w_cpu_clk or negedge rst_n) begin : RESET_SYNCHRONIZER
        if (!rst_n) r_rst_n_sync <= 2'b00;
        else        r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
    end : RESET_SYNCHRONIZER

    always_ff @(posedge w_cpu_clk or negedge w_cpu_rstn) begin : HEARTBEAT_COUNTER
        if (!w_cpu_rstn) r_heartbeat <= 25'd0;
        else             r_heartbeat <= r_heartbeat + 25'd1;
    end : HEARTBEAT_COUNTER

    // Shared i_/d_ to SDRAM sequencer: HSIZE-aware byte/halfword/word transfers.
    // (Carried over from the rzrd top unchanged; the 24-bit halfword command address
    //  indexes the full 16M-halfword / 256 Mbit space.)
    always_ff @(posedge w_cpu_clk or negedge w_cpu_rstn) begin : SDRAM_ARB
        if (!w_cpu_rstn) begin
            r_sdram_state      <= ST_SDRAM_IDLE;
            r_sdram_cmd_valid  <= 1'b0;
            r_sdram_cmd_write  <= 1'b0;
            r_sdram_cmd_addr   <= 24'd0;
            r_sdram_cmd_wdata  <= 16'd0;
            r_sdram_cmd_wstrb  <= 2'b11;
            r_sdram_owner_is_i <= 1'b0;
            r_sdram_xact_write <= 1'b0;
            r_sdram_xact_hsize <= 3'b010;
            r_sdram_xact_addr  <= 32'd0;
            r_sdram_xact_wdata <= 32'd0;
            r_sdram_cmd0_addr  <= 24'd0;
            r_sdram_cmd1_addr  <= 24'd0;
            r_sdram_cmd0_wdata <= 16'd0;
            r_sdram_cmd1_wdata <= 16'd0;
            r_sdram_cmd0_wstrb <= 2'b11;
            r_sdram_cmd1_wstrb <= 2'b11;
            r_sdram_cmd0_upper <= 1'b0;
            r_sdram_cmd1_upper <= 1'b1;
            r_sdram_need_cmd1  <= 1'b1;
            r_sdram_read_accum <= 32'd0;
            r_sdram_read_mask  <= 32'hFFFF_FFFF;
            r_sdram_i_rdata    <= 32'd0;
            r_sdram_d_rdata    <= 32'd0;
            r_sdram_done_i     <= 1'b0;
            r_sdram_done_d     <= 1'b0;
        end
        else begin
            r_sdram_cmd_valid <= 1'b0;
            r_sdram_done_i    <= 1'b0;
            r_sdram_done_d    <= 1'b0;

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
    // >>PORT-MAP RECONCILIATION<< Every instance below is wired to the EXPECTED updated
    // module interface for this board. Confirm each port name/width against your RTL.

    // mips32_1 CPU (single core). i_ uses boot ROM; d_ uses SDRAM + APB bridge.
    mips32_1
    #(  //--------------------------------
        // Parameters
        //-------------------------
        .A       ( 32 ),
        .D       ( 32 ),
        .CORE_ID ( 0  ))
    u_cpu
    (   //---------------------------------------
        // Global signals
        //--------------------------------------
        .clk      ( w_cpu_clk      ),
        .rstn     ( w_cpu_rstn     ),
        .i_HSEL   ( w_cpu_i_HSEL   ),
        .i_HWRITE ( w_cpu_i_HWRITE ),
        .i_HTRANS ( w_cpu_i_HTRANS ),
        .i_HSIZE  ( w_cpu_i_HSIZE  ),
        .i_HPROT  ( w_cpu_i_HPROT  ),
        .i_HADDR  ( w_cpu_i_HADDR  ),
        .i_HWDATA ( w_cpu_i_HWDATA ),
        .i_HRDATA ( w_i_HRDATA_mux ),
        .i_HREADY ( w_i_HREADY     ),
        .d_HSEL   ( w_cpu_d_HSEL   ),
        .d_HWRITE ( w_cpu_d_HWRITE ),
        .d_HTRANS ( w_cpu_d_HTRANS ),
        .d_HSIZE  ( w_cpu_d_HSIZE  ),
        .d_HPROT  ( w_cpu_d_HPROT  ),
        .d_HADDR  ( w_cpu_d_HADDR  ),
        .d_HWDATA ( w_cpu_d_HWDATA ),
        .d_HRDATA ( w_d_HRDATA     ),
        .d_HREADY ( w_d_HREADY     ),
        .hw_irq   ( w_cpu_irq      )
    );

    boot_rom_ahb u_boot_rom (
        .i_addr  ( w_cpu_i_HADDR  ),
        .o_rdata ( w_cpu_i_HRDATA )
    );

    ahb_to_apb_bridge #(
        .ADDR_BITS (32),
        .DATA_BITS (32)
    ) u_d_bridge (
        .clk      ( w_cpu_clk       ),
        .rstn     ( w_cpu_rstn      ),
        .HSEL     ( w_periph_hsel   ),
        .HWRITE   ( w_cpu_d_HWRITE  ),
        .HTRANS   ( w_cpu_d_HTRANS  ),
        .HSIZE    ( w_cpu_d_HSIZE   ),
        .HADDR    ( w_cpu_d_HADDR   ),
        .HWDATA   ( w_cpu_d_HWDATA  ),
        .HRDATA   ( w_bridge_HRDATA ),
        .HREADY   ( w_bridge_HREADY ),
        .PSEL     ( w_apb_psel      ),
        .PENABLE  ( w_apb_penable   ),
        .PWRITE   ( w_apb_pwrite    ),
        .PADDR    ( w_apb_paddr     ),
        .PWDATA   ( w_apb_pwdata    ),
        .PRDATA   ( w_apb_prdata    ),
        .PREADY   ( w_apb_pready    ),
        .PSLVERR  ( w_apb_pslverr   )
    );

    // APB peripheral cluster. >>VERIFY<< this matches your UPDATED apb_peripherals for
    // this board: 12-bit VGA buses, DUAL PS/2 (kbd + mouse), and the SPI-NOR + microSD
    // slots. (The rzrd version had 3-bit VGA, single PS/2, and no flash/SD slots.)
    apb_peripherals u_apb_peripherals (
        .i_clk           ( w_cpu_clk      ),
        .i_rstn          ( w_cpu_rstn     ),
        .i_apb_psel      ( w_apb_psel     ),
        .i_apb_penable   ( w_apb_penable  ),
        .i_apb_pwrite    ( w_apb_pwrite   ),
        .i_apb_paddr     ( w_apb_paddr    ),
        .i_apb_pwdata    ( w_apb_pwdata   ),
        .o_apb_prdata    ( w_apb_prdata   ),
        .o_apb_pready    ( w_apb_pready   ),
        .o_apb_pslverr   ( w_apb_pslverr  ),
        //--------------------------------------//---------------------------------------
        // PS/2 keyboard + mouse                // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .t_ps2_kbd_clk   ( ps2_kbd_clk       ), // [ 1] Keyboard clock (bidir, BSS138 to 5V)
        .t_ps2_kbd_data  ( ps2_kbd_data      ), // [ 1] Keyboard data
        .t_ps2_mouse_clk ( ps2_mouse_clk     ), // [ 1] Mouse clock
        .t_ps2_mouse_data( ps2_mouse_data    ), // [ 1] Mouse data
        //--------------------------------------//---------------------------------------
        // UART                                 // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .i_uart_rxd      ( uart_rxd          ), // [ 1] FPGA RX
        .o_uart_txd      ( uart_txd          ), // [ 1] FPGA TX
        //--------------------------------------//---------------------------------------
        // I2C bus 0 / bus 1                    // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .t_i2c0_scl      ( i2c0_scl          ), // [ 1] Bus 0 clock (open-drain)
        .t_i2c0_sda      ( i2c0_sda          ), // [ 1] Bus 0 data
        .t_i2c1_scl      ( i2c1_scl          ), // [ 1] Bus 1 clock
        .t_i2c1_sda      ( i2c1_sda          ), // [ 1] Bus 1 data
        //--------------------------------------//---------------------------------------
        // 12-bit VGA                           // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .o_vga_hsync     ( vga_hsync         ), // [ 1] Horizontal sync
        .o_vga_vsync     ( vga_vsync         ), // [ 1] Vertical sync
        .o_vga_r         ( vga_r             ), // [ 4] Red   (MSB..LSB into the ladder)
        .o_vga_g         ( vga_g             ), // [ 4] Green (MSB..LSB into the ladder)
        .o_vga_b         ( vga_b             ), // [ 4] Blue  (MSB..LSB into the ladder)
        //--------------------------------------//---------------------------------------
        // SPI-NOR (BIOS) + microSD (disk)      // Size & Descriptions
        //--------------------------------------//---------------------------------------
        .o_flash_cs_n    ( flash_cs_n     ),
        .o_flash_clk     ( flash_clk      ),
        .t_flash_io      ( T_FLASH_IO       ),
        .o_sdcard_clk    ( O_SDCARD_CLK     ),
        .t_sdcard_cmd    ( sdcard_cmd     ),
        .t_sdcard_dat    ( sdcard_dat     ),
        .i_sdcard_cd     ( sdcard_cd      ),
        //--------------------------------------//---------------------------------------
        // Interrupts
        //--------------------------------------//---------------------------------------
        .o_irq           ( w_periph_irq   )
    );

    // 256 Mbit SDR SDRAM controller. >>VERIFY<< this is the 256Mb re-param of the
    // controller engine (ROW_BITS=13, COL_BITS=9, T_REFI_NS=7800); same cmd/rsp
    // interface as sdram_hy57v641620_controller. sd_a is 13-bit here.
    sdram_256m16_controller
    #(  //--------------------------------------//---------------------------------------
        // Parameters
        //--------------------------------------//---------------------------------------
        .CLK_HZ          ( 25_000_000        ))
    u_sdram_controller
    (   //--------------------------------------//---------------------------------------
        // Global signals                       // Size & Description(s)
        //--------------------------------------//---------------------------------------
        .i_clk           ( w_cpu_clk         ), // [ 1] Controller clock (25 MHz)
        .i_rstn          ( w_cpu_rstn        ), // [ 1] Active-high reset
        //--------------------------------------//---------------------------------------
        // Command interface (to CPU-side sequencer)
        //--------------------------------------//---------------------------------------
        .i_cmd_valid     ( r_sdram_cmd_valid ), // [ 1] Command valid strobe (1 cycle)
        .i_cmd_write     ( r_sdram_cmd_write ), // [ 1] Command type: 1=write, 0=read
        .i_cmd_addr      ( r_sdram_cmd_addr  ), // [24] Halfword-aligned SDRAM address (A0=0 for word, A0=1 for upper half)
        .i_cmd_wdata     ( r_sdram_cmd_wdata ), // [16] Write data (for write commands)
        .i_cmd_wstrb     ( r_sdram_cmd_wstrb ), // [ 2] Write strobe (for write commands; bit 0 = lower half, bit 1 = upper half)
        .o_cmd_ready     ( w_sdram_cmd_ready ), // [ 1] Command ready / accept (1 cycle)
        .o_rsp_valid     ( w_sdram_rsp_valid ), // [ 1] Response valid strobe (1 cycle)
        .o_rsp_rdata     ( w_sdram_rsp_rdata ), // [16] Read data (for read commands)
        .o_init_done     ( w_sdram_init_done ), // [ 1] Initialization done (controller ready)
        .o_busy          ( w_sdram_busy      ), // [ 1] Busy flag (controller is processing a command)
        //--------------------------------------//---------------------------------------
        // SDRAM interface                      // Size & Description(s)
        //--------------------------------------//---------------------------------------
        .o_sd_clk        ( sd_clk            ), // [ 1] SDRAM clock (connect to board pin; SDRAM receives this directly, so no phase shift here)
        .o_sd_cke        ( sd_cke            ), // [ 1] SDRAM clock enable
        .o_sd_cs_n       ( sd_cs_n           ), // [ 1] SDRAM chip select (active-low)
        .o_sd_ras_n      ( sd_ras_n          ), // [ 1] SDRAM row address strobe (active-low)
        .o_sd_cas_n      ( sd_cas_n          ), // [ 1] SDRAM column address strobe (active-low)
        .o_sd_we_n       ( sd_we_n           ), // [ 1] SDRAM write enable (active-low)
        .o_sd_ldqm       ( sd_ldqm           ), // [ 1] SDRAM DQ0..7 mask (active-high)
        .o_sd_udqm       ( sd_udqm           ), // [ 1] SDRAM DQ8..15 mask (active-high)
        .o_sd_bs         ( sd_bs             ), // [ 2] SDRAM bank select
        .o_sd_a          ( sd_a              ), // [13] SDRAM address bus (A0-A12)
        .io_sd_dq        ( sd_dq             ));// [16] SDRAM data bus (DQ0-DQ15, bidirectional)

endmodule : fpga_top
`default_nettype wire
