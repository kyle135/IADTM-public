//---------------------------------------------------------------------------------------
// Top-level FPGA module for the ML505 board with XC5VLX50T FPGA.
//
// Gate 1 (board shell/GPIO): reset synchronization, button debounce, and a
// heartbeat/switch-mirror LED diagnostic.
// CPU: a single-core mips32_1x1 (5-stage pipelined MIPS32, iadtm_ip/units/cpu)
// is the sole master on both the boot-ROM/SRAM instruction bus and the
// SRAM/peripheral data bus - it replaces the earlier apb_bist_sequencer as
// the APB master (Gate 2's hardware UART/I2C BIST sequencer is retired; that
// coverage moves to CPU-driven software going forward). Memory map:
//   0x0000_0000 .. (SRAM, 24-bit word address)   - main memory, both ports
//   0x1000_0000 .. 0x1000_FFFF (peripherals)     - data port only, via
//       ahb_to_apb_bridge -> ml505_apb_peripherals (UART x2 + I2C EEPROM)
//   0x1FC0_0000 .. 0x1FC0_FFFF (boot ROM, 64 KB) - instruction port only
// boot_rom.hex (iadtm_ip/units/cpu/mips32_1x1/hdl/) is currently an all-NOP
// placeholder - no real firmware has been written yet.
// Gate 3 (ZBT SRAM): zbt_sram_controller (iadtm_ip/units/memory) drives the
// on-board ZBT SRAM. Its command port is time-shared, via sw[7] ("CPU mode"),
// between sram_walking_bist (data-pattern + walking-address test, sw[7]=0)
// and the CPU's ml505_ahb_sram_arb (sw[7]=1) - only the selected source's
// commands reach the physical SRAM pins; the other source runs open-loop on
// broadcast read data and its results are not meaningful while deselected.
// zbt_sram_controller does not compensate for PCB trace delay via the SRAM's
// clock-feedback pin (sram_zbt_clk_fb is wired in but currently just sunk) -
// see its README for why.
// Gate 5 (SysACE): sysace_mpu_controller (iadtm_ip/units/peripheral/sysace)
// runs the async MPU bus cycles; sysace_bist attempts device detection, CF
// presence, and a best-effort sector-read sequence. ITS REGISTER MAP IS
// UNVERIFIED (written from memory, not the DS080/UG080 datasheet) - see
// that unit's README before trusting o_dev_detect/o_cf_present/
// o_rd_pass against real hardware.
// Gate 7 (DVI): the on-board DVI connector goes through a Chrontel CH7301C
// transmitter chip (confirmed via UG347 and the community ML505 UCF
// collection's pin list - 12 parallel data pins, not 4 differential TMDS
// pairs), driven here by iadtm_ip/units/display/ch7301c's ch7301c_dvi_tx.
// A DCM_ADV generates the ~25 MHz pixel clock (not exact 640x480 timing's
// 25.175 MHz - DCM_ADV's CLKFX ratio is integer-only; ~0.7% off is within
// typical monitor tolerance) from i_clk. An 8-band horizontal color-bar
// test pattern (r_dvi_red/green/blue, driven from the core's own h_count
// output) exercises the clock/data lanes per Gate 7's acceptance criterion;
// there is no real video source yet. See ch7301c_dvi_tx's own unit README
// for where its register sequence and DDR data format came from (Xilinx's
// own xps_tft_v2_01_a EDK reference core for this exact chip family, not a
// third-party guess) and its verification status.
//
// CPU integration note: this was the first time mips32_1 was taken through
// the sv2v -> XST 14.7 flow (its only other integration, on qmtech_ep4cgx150,
// uses Quartus's native SystemVerilog support). That surfaced several latent
// XST-only issues in the shared iadtm_ip math/CPU library (now fixed there:
// $clog2 unsupported by XST at all, genvar/generate-for with indexed
// part-select, `always @(*)` sensitivity-list inference on memory-array
// reads, a for-loop-nested-in-if pattern, and a non-synthesizable "behavioral
// placeholder" default in the divide architecture selector) - see those
// files' own comments for specifics. `make bit` completes cleanly: 0 XST
// errors, 0 NGDBUILD/MAP/PAR errors, PAR Timing Score 0 (all constraints
// met, including the 100 MHz i_clk domain), all signals routed. Not yet
// tested against physical hardware.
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
    output wire [4:0] led_pos,               // "LED Positions" bank (separate 5-LED group)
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
    inout  wire [15:0]  sysace_mpd,         // Bidirectional data bus
    //--------------------------------------//-------------------------------------------
    // DVI (Chrontel CH7301C)               // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire         dvi_reset_n,        // CH7301C hardware reset, active-low
    output wire         dvi_clk_p,          // Differential pixel clock+
    output wire         dvi_clk_n,          // Differential pixel clock-
    output wire [11:0]  dvi_data,           // 12-bit DDR video data bus
    output wire         dvi_hsync,          // HSync to the chip
    output wire         dvi_vsync,          // VSync to the chip
    output wire         dvi_de,             // DataEnable to the chip
    input  wire         dvi_gpio1,          // CH7301C GPIO1 (hotplug/interrupt; not used yet, sunk)
    inout  wire         dvi_scl,            // Video I2C clock (separate bus from iic_scl's EEPROM bus)
    inout  wire         dvi_sda             // Video I2C data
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
    // ahb_to_apb_bridge <-> ml505_apb_peripherals bus (driven by the CPU's d_ port)
    wire        w_apb_psel;                 // APB peripheral select
    wire        w_apb_penable;              // APB peripheral enable
    wire        w_apb_pwrite;               // APB write enable
    wire [31:0] w_apb_paddr;                // APB peripheral address (bridge is 32-bit; low 9 bits used)
    wire [31:0] w_apb_pwdata;               // APB write data
    wire [31:0] w_apb_prdata;               // APB read data
    wire        w_apb_pready;               // APB ready
    wire        w_apb_pslverr;              // APB slave error
    // CPU (mips32_1x1) AHB-Lite instruction port
    wire        w_cpu_i_HSEL;                // Instruction HSEL
    wire        w_cpu_i_HWRITE;              // Instruction HWRITE
    wire [2:0]  w_cpu_i_HSIZE;               // Instruction HSIZE
    wire [1:0]  w_cpu_i_HTRANS;              // Instruction HTRANS
    wire [3:0]  w_cpu_i_HPROT;               // Instruction HPROT (unused downstream)
    wire [31:0] w_cpu_i_HADDR;               // Instruction HADDR
    wire [31:0] w_cpu_i_HWDATA;              // Instruction HWDATA (unused - fetch is read-only)
    wire [31:0] w_cpu_i_HRDATA;              // Instruction HRDATA (muxed: boot ROM / SRAM)
    wire        w_cpu_i_HREADY;              // Instruction HREADY (muxed)
    // CPU (mips32_1x1) AHB-Lite data port
    wire        w_cpu_d_HSEL;                // Data HSEL
    wire        w_cpu_d_HWRITE;              // Data HWRITE
    wire [2:0]  w_cpu_d_HSIZE;               // Data HSIZE
    wire [1:0]  w_cpu_d_HTRANS;              // Data HTRANS
    wire [3:0]  w_cpu_d_HPROT;               // Data HPROT (unused downstream)
    wire [31:0] w_cpu_d_HADDR;               // Data HADDR
    wire [31:0] w_cpu_d_HWDATA;              // Data HWDATA
    wire [31:0] w_cpu_d_HRDATA;              // Data HRDATA (muxed: peripherals / SRAM)
    wire        w_cpu_d_HREADY;              // Data HREADY (muxed)
    // Instruction/data address decode
    wire        w_i_bootrom_sel;             // Instruction port targets the boot ROM window
    wire        w_d_periph_sel;              // Data port targets the peripheral window
    // Boot ROM (instruction port only)
    wire [31:0] w_bootrom_HRDATA;            // Boot ROM read data
    wire        w_bootrom_HREADY;            // Boot ROM ready (always 1; wired through for clarity)
    // ahb_to_apb_bridge AHB-side outputs (data port only)
    wire [31:0] w_apb_prdata_ahb;            // Bridge HRDATA (AHB side, to CPU d_ port)
    wire        w_apb_hready_ahb;            // Bridge HREADY (AHB side, to CPU d_ port)
    // AHB<->SRAM arbiter (CPU mode) outputs
    wire [31:0] w_arb_i_HRDATA;              // Arbiter instruction port read data
    wire        w_arb_i_HREADY;              // Arbiter instruction port ready
    wire [31:0] w_arb_d_HRDATA;              // Arbiter data port read data
    wire        w_arb_d_HREADY;              // Arbiter data port ready
    wire        w_arb_req;                   // Arbiter -> SRAM mux: request
    wire        w_arb_wr_en;                 // Arbiter -> SRAM mux: write enable
    wire [23:0] w_arb_addr;                  // Arbiter -> SRAM mux: address
    wire [3:0]  w_arb_byte_en;                // Arbiter -> SRAM mux: byte enable
    wire [31:0] w_arb_wdata;                  // Arbiter -> SRAM mux: write data
    // BIST/CPU SRAM mode select (sw[7]: 1 = CPU owns SRAM, 0 = sram_walking_bist owns SRAM)
    wire        w_cpu_sram_mode;             // Mode select, from sw[7]
    // ZBT SRAM controller (command port; source muxed by w_cpu_sram_mode)
    wire        w_sram_req;                 // SRAM request
    wire        w_sram_wr_en;                // SRAM write enable
    wire [23:0] w_sram_adr;                 // SRAM address
    wire [3:0]  w_sram_byte_en;             // SRAM byte enable
    wire [31:0] w_sram_wdat;                // SRAM write data
    wire [31:0] w_sram_rdat;                // SRAM read data
    wire        w_sram_rdat_val;            // SRAM read data valid
    wire [31:0] w_sram_dq_out;              // SRAM data output
    wire        w_sram_dq_oe;               // SRAM data output enable
    // sram_walking_bist port (only reaches the physical SRAM when w_cpu_sram_mode=0)
    wire        w_bist_req;                 // BIST request
    wire        w_bist_wr_en;                // BIST write enable
    wire [23:0] w_bist_addr;                 // BIST address
    wire [3:0]  w_bist_byte_en;              // BIST byte enable
    wire [31:0] w_bist_wdata;                 // BIST write data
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
    // DVI pixel clock generation (100 MHz i_clk -> ~25 MHz clk_pixel via DCM_ADV)
    wire        w_dcm_clkfb;                // DCM feedback (BUFG'd CLK0)
    wire        w_dcm_clk0;                 // DCM CLK0 (raw, pre-BUFG)
    wire        w_dcm_clkfx;                // DCM CLKFX (raw, pre-BUFG)
    wire        w_dcm_locked;               // DCM locked status
    wire        w_clk_pixel;                // ~25 MHz pixel clock (BUFG'd CLKFX)
    // DVI (ch7301c_dvi_tx) signals
    reg  [2:0]  r_dvi_init_state = 3'd0;    // One-shot I2C-init pulse generator
    reg         r_dvi_start_init = 1'b0;    // 1-cycle pulse into ch7301c_dvi_tx
    wire        w_dvi_init_done;            // CH7301C init sequence complete
    wire        w_dvi_init_bus_err;         // I2C bus error during CH7301C init
    wire        w_dvi_scl_oen;              // Video I2C SCL drive
    wire        w_dvi_sda_oen;              // Video I2C SDA drive
    wire [10:0] w_dvi_h_count;              // DVI timing: horizontal pixel counter
    wire [10:0] w_dvi_v_count;              // DVI timing: vertical line counter (unused)
    wire        w_dvi_active_video;         // DVI timing: active display area (unused directly)
    reg  [5:0]  r_dvi_red, r_dvi_green, r_dvi_blue; // Test-pattern generator output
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

    // CPU address decode. Instruction port: boot ROM is a dedicated 64 KB
    // window; everything else goes to SRAM (data reads of the boot ROM
    // region are NOT supported - out of scope for this bring-up). Data port:
    // peripherals are a dedicated 64 KB window; everything else goes to SRAM.
    assign w_i_bootrom_sel = w_cpu_i_HSEL & (w_cpu_i_HADDR[31:16] == 16'h1FC0);
    assign w_d_periph_sel  = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:16] == 16'h1000);

    assign w_cpu_i_HRDATA = w_i_bootrom_sel ? w_bootrom_HRDATA  : w_arb_i_HRDATA;
    assign w_cpu_i_HREADY = w_i_bootrom_sel ? w_bootrom_HREADY  : w_arb_i_HREADY;
    assign w_cpu_d_HRDATA = w_d_periph_sel  ? w_apb_prdata_ahb  : w_arb_d_HRDATA;
    assign w_cpu_d_HREADY = w_d_periph_sel  ? w_apb_hready_ahb  : w_arb_d_HREADY;

    // SRAM command-port mux: sw[7] selects whether the CPU's AHB arbiter or
    // the standalone sram_walking_bist drives the physical SRAM this cycle.
    // See the module header for the caveat on the deselected source.
    assign w_cpu_sram_mode = sw[7];
    assign w_sram_req      = w_cpu_sram_mode ? w_arb_req     : w_bist_req;
    assign w_sram_wr_en    = w_cpu_sram_mode ? w_arb_wr_en   : w_bist_wr_en;
    assign w_sram_adr      = w_cpu_sram_mode ? w_arb_addr    : w_bist_addr;
    assign w_sram_byte_en  = w_cpu_sram_mode ? w_arb_byte_en : w_bist_byte_en;
    assign w_sram_wdat     = w_cpu_sram_mode ? w_arb_wdata   : w_bist_wdata;

    // LEDs: heartbeat, SRAM-mode indicator, SRAM BIST pass/fail (meaningful
    // only in BIST mode), SysACE gate, debounced-button/switch diagnostic.
    assign led[7]   = r_heartbeat_cnt[25];
    assign led[6]   = w_cpu_sram_mode;
    assign led[5]   = w_pattern_pass & w_walk_pass;
    assign led[4]   = w_sysace_dev_detect & ~w_sysace_fail;
    assign led[3]   = w_pattern_fail | w_walk_fail | w_sysace_fail;
    assign led[2]   = w_sysace_cf_present;
    assign led[1:0] = sw[1:0] ^ {2{w_btn_clean[0]}};

    // "LED Positions" bank: direct one-to-one debounced-button diagnostic
    // (led_pos[n] lit while btn[n] is held), independent of the 8-LED bank
    // above so button state can be read without disturbing it.
    assign led_pos  = w_btn_clean;

    // DVI: reset released together with the board reset; open-drain I2C bus
    // (same idiom as apb_i2c's io_scl/io_sda tri-stating).
    assign dvi_reset_n = w_rst_n;
    assign dvi_scl      = w_dvi_scl_oen ? 1'bz : 1'b0;
    assign dvi_sda      = w_dvi_sda_oen ? 1'bz : 1'b0;

    wire w_unused = &{1'b0, w_apb_pslverr, sw[6:2],
                      sram_zbt_clk_fb, w_sram_bist_done,
                      w_sysace_done, w_sysace_ver, w_sysace_rd_pass,
                      sysace_mpirq, w_cpu_i_HPROT, w_cpu_d_HPROT,
                      w_cpu_i_HWDATA, dvi_gpio1, w_dvi_init_bus_err,
                      w_dvi_v_count, w_dvi_active_video};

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

    // DVI CH7301C init: one-shot start pulse once the pixel-clock DCM locks
    // (matching the chip's own requirement to be configured before it
    // produces any usable output - see ch7301c_init's README). Holds in a
    // wait state indefinitely if the DCM never locks, which is the correct,
    // safe behavior (never issue I2C traffic against a clock that isn't
    // running/stable yet).
    localparam [2:0] DVI_INIT_WAIT_LOCK = 3'd0,
                      DVI_INIT_PULSE    = 3'd1,
                      DVI_INIT_DONE     = 3'd2;
    always @(posedge w_clk_pixel or negedge w_rst_n) begin
        if (!w_rst_n) begin
            r_dvi_init_state <= DVI_INIT_WAIT_LOCK;
            r_dvi_start_init <= 1'b0;
        end
        else begin
            r_dvi_start_init <= 1'b0;
            case (r_dvi_init_state)
                DVI_INIT_WAIT_LOCK: begin
                    if (w_dcm_locked) begin
                        r_dvi_start_init <= 1'b1;
                        r_dvi_init_state <= DVI_INIT_PULSE;
                    end
                end
                DVI_INIT_PULSE: begin
                    r_dvi_init_state <= DVI_INIT_DONE;
                end
                default: ; // DVI_INIT_DONE: park here
            endcase
        end
    end

    // DVI test-pattern generator: 8 horizontal color bars, banded on
    // w_dvi_h_count's upper bits (a bring-up pattern for Gate 7's stated
    // goal of "a known test pattern with verified clock and data lanes",
    // not an exact-timing color-bar spec). Blanking during non-active video
    // is handled inside ch7301c_video_if (see its README), so this doesn't
    // need to gate on active_video itself.
    always @(posedge w_clk_pixel or negedge w_rst_n) begin
        if (!w_rst_n) begin
            r_dvi_red   <= 6'h00;
            r_dvi_green <= 6'h00;
            r_dvi_blue  <= 6'h00;
        end
        else begin
            case (w_dvi_h_count[8:6])
                3'd0: {r_dvi_red, r_dvi_green, r_dvi_blue} <= {6'h3F, 6'h3F, 6'h3F}; // white
                3'd1: {r_dvi_red, r_dvi_green, r_dvi_blue} <= {6'h3F, 6'h3F, 6'h00}; // yellow
                3'd2: {r_dvi_red, r_dvi_green, r_dvi_blue} <= {6'h00, 6'h3F, 6'h3F}; // cyan
                3'd3: {r_dvi_red, r_dvi_green, r_dvi_blue} <= {6'h00, 6'h3F, 6'h00}; // green
                3'd4: {r_dvi_red, r_dvi_green, r_dvi_blue} <= {6'h3F, 6'h00, 6'h3F}; // magenta
                3'd5: {r_dvi_red, r_dvi_green, r_dvi_blue} <= {6'h3F, 6'h00, 6'h00}; // red
                3'd6: {r_dvi_red, r_dvi_green, r_dvi_blue} <= {6'h00, 6'h00, 6'h3F}; // blue
                default: {r_dvi_red, r_dvi_green, r_dvi_blue} <= {6'h00, 6'h00, 6'h00}; // black
            endcase
        end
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

    mips32_1x1
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .ADDR_BITS           ( 32               ), // Address width of AHB interfaces
        .DATA_BITS           ( 32               )) // Data width of AHB interfaces
    u_cpu                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk                 ( i_clk            ), // [ 1] CPU clock (matches everything else on this board)
        .rst_n                ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // Instruction AHB master                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_HSEL              ( w_cpu_i_HSEL     ), // [ 1] Instruction HSEL
        .i_HADDR             ( w_cpu_i_HADDR    ), // [32] Instruction HADDR
        .i_HWRITE            ( w_cpu_i_HWRITE   ), // [ 1] Instruction HWRITE
        .i_HSIZE             ( w_cpu_i_HSIZE    ), // [ 3] Instruction HSIZE
        .i_HTRANS            ( w_cpu_i_HTRANS   ), // [ 2] Instruction HTRANS
        .i_HPROT             ( w_cpu_i_HPROT    ), // [ 4] Instruction HPROT
        .i_HWDATA            ( w_cpu_i_HWDATA   ), // [32] Instruction HWDATA (unused - reads only)
        .i_HRDATA            ( w_cpu_i_HRDATA   ), // [32] Instruction HRDATA
        .i_HREADY            ( w_cpu_i_HREADY   ), // [ 1] Instruction HREADY
        .i_HRESP             ( 2'b00            ), // [ 2] Instruction HRESP (no slave reports errors)
        //-----------------------------------------//------------------------------------
        // Data AHB master                         // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .d_HSEL              ( w_cpu_d_HSEL     ), // [ 1] Data HSEL
        .d_HADDR             ( w_cpu_d_HADDR    ), // [32] Data HADDR
        .d_HWRITE            ( w_cpu_d_HWRITE   ), // [ 1] Data HWRITE
        .d_HSIZE             ( w_cpu_d_HSIZE    ), // [ 3] Data HSIZE
        .d_HTRANS            ( w_cpu_d_HTRANS   ), // [ 2] Data HTRANS
        .d_HPROT             ( w_cpu_d_HPROT    ), // [ 4] Data HPROT
        .d_HWDATA            ( w_cpu_d_HWDATA   ), // [32] Data HWDATA
        .d_HRDATA            ( w_cpu_d_HRDATA   ), // [32] Data HRDATA
        .d_HREADY            ( w_cpu_d_HREADY   ), // [ 1] Data HREADY
        .d_HRESP             ( 2'b00            ));// [ 2] Data HRESP (no slave reports errors)

    boot_rom_ahb
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                   ( 32               ), // AHB address width
        .D                   ( 32               ), // AHB data width
        .DEPTH_WORDS         ( 16384            ), // 64 KB = 16K x 32-bit words
        .HEX_FILE            ( "../../../../iadtm_ip/units/cpu/mips32_1x1/hdl/boot_rom.hex" ))
    u_boot_rom                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk                 ( i_clk            ), // [ 1] Clock
        .rst_n                ( w_rst_n           ), // [ 1] Active-low reset
        //-----------------------------------------//------------------------------------
        // AHB-Lite Slave Port                     // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .HSEL                ( w_i_bootrom_sel  ), // [ 1] Boot ROM select (decoded from CPU i_ port)
        .HWRITE              ( w_cpu_i_HWRITE   ), // [ 1] Write enable (ignored - ROM is read-only)
        .HTRANS              ( w_cpu_i_HTRANS   ), // [ 2] Transfer type
        .HSIZE               ( w_cpu_i_HSIZE    ), // [ 3] Transfer size
        .HADDR               ( w_cpu_i_HADDR    ), // [32] Transfer address
        .HWDATA              ( w_cpu_i_HWDATA   ), // [32] Write data (ignored)
        .HRDATA              ( w_bootrom_HRDATA ), // [32] Read data to master
        .HREADY              ( w_bootrom_HREADY ));// [ 1] Ready (always 1 - single-cycle, no wait states)

    ahb_to_apb_bridge
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .ADDR_BITS           ( 32               ), // Width of HADDR/PADDR
        .DATA_BITS           ( 32               )) // Width of HWDATA/HRDATA/PWDATA/PRDATA
    u_ahb_apb_bridge                               //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk                 ( i_clk            ), // [ 1] Clock
        .rst_n                ( w_rst_n           ), // [ 1] Active-low synchronous reset
        //-----------------------------------------//------------------------------------
        // AHB-Lite Slave Interface                // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .HSEL                ( w_d_periph_sel   ), // [ 1] Bus select (decoded from CPU d_ port)
        .HWRITE              ( w_cpu_d_HWRITE   ), // [ 1] Write enable
        .HTRANS              ( w_cpu_d_HTRANS   ), // [ 2] Transfer type
        .HSIZE               ( w_cpu_d_HSIZE    ), // [ 3] Transfer size (unused - pass-through)
        .HADDR               ( w_cpu_d_HADDR    ), // [32] Byte address
        .HWDATA              ( w_cpu_d_HWDATA   ), // [32] Write data
        .HRDATA              ( w_apb_prdata_ahb ), // [32] Read data
        .HREADY              ( w_apb_hready_ahb ), // [ 1] Ready / stall
        //-----------------------------------------//------------------------------------
        // APB3 Master Interface                   // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .PSEL                ( w_apb_psel       ), // [ 1] Peripheral select
        .PENABLE             ( w_apb_penable    ), // [ 1] Enable (asserted in access phase)
        .PWRITE              ( w_apb_pwrite     ), // [ 1] Write enable
        .PADDR               ( w_apb_paddr      ), // [32] Byte address
        .PWDATA              ( w_apb_pwdata     ), // [32] Write data
        .PRDATA              ( w_apb_prdata     ), // [32] Read data from slave
        .PREADY              ( w_apb_pready     ), // [ 1] Slave ready
        .PSLVERR             ( w_apb_pslverr    ));// [ 1] Slave error (logged, not forwarded)

    ml505_ahb_sram_arb
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AW                  ( 24               ), // SRAM word-address width
        .DW                  ( 32               )) // AHB/SRAM data width
    u_sram_arb                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ), // [ 1] Clock
        .i_rst_n             ( w_rst_n          ), // [ 1] Active-low asynchronous reset
        //-----------------------------------------//------------------------------------
        // Instruction AHB-Lite slave port          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_i_HSEL            ( w_cpu_i_HSEL & ~w_i_bootrom_sel ), // [ 1] Select (SRAM region only)
        .i_i_HWRITE          ( w_cpu_i_HWRITE   ), // [ 1] Write enable
        .i_i_HTRANS          ( w_cpu_i_HTRANS   ), // [ 2] Transfer type
        .i_i_HSIZE           ( w_cpu_i_HSIZE    ), // [ 3] Transfer size
        .i_i_HADDR           ( w_cpu_i_HADDR    ), // [32] Byte address
        .i_i_HWDATA          ( w_cpu_i_HWDATA   ), // [32] Write data (unused)
        .o_i_HRDATA          ( w_arb_i_HRDATA   ), // [32] Read data
        .o_i_HREADY          ( w_arb_i_HREADY   ), // [ 1] Ready
        //-----------------------------------------//------------------------------------
        // Data AHB-Lite slave port                 // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_d_HSEL            ( w_cpu_d_HSEL & ~w_d_periph_sel ), // [ 1] Select (SRAM region only)
        .i_d_HWRITE          ( w_cpu_d_HWRITE   ), // [ 1] Write enable
        .i_d_HTRANS          ( w_cpu_d_HTRANS   ), // [ 2] Transfer type
        .i_d_HSIZE           ( w_cpu_d_HSIZE    ), // [ 3] Transfer size
        .i_d_HADDR           ( w_cpu_d_HADDR    ), // [32] Byte address
        .i_d_HWDATA          ( w_cpu_d_HWDATA   ), // [32] Write data
        .o_d_HRDATA          ( w_arb_d_HRDATA   ), // [32] Read data
        .o_d_HREADY          ( w_arb_d_HREADY   ), // [ 1] Ready
        //-----------------------------------------//------------------------------------
        // Generic memory-controller command port   // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_req               ( w_arb_req        ), // [ 1] Request
        .o_wr_en             ( w_arb_wr_en      ), // [ 1] Write enable
        .o_addr              ( w_arb_addr       ), // [24] Word address
        .o_byte_en           ( w_arb_byte_en    ), // [ 4] Byte enable
        .o_wdata             ( w_arb_wdata      ), // [32] Write data
        .i_rdata             ( w_sram_rdat      ), // [32] Read data (broadcast from the real controller)
        .i_rdata_valid       ( w_sram_rdat_val  ));// [ 1] Read data valid (broadcast)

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
        .i_apb_paddr         ( w_apb_paddr[8:0] ), // [ 9] APB address (bridge's PADDR is 32-bit; only low 9 bits are decoded)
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
        .i_addr              ( w_sram_adr       ), // [AW] SRAM address
        .i_byte_en           ( w_sram_byte_en   ), // [DW/8] SRAM byte enable signal
        .i_wdata             ( w_sram_wdat      ), // [DW] SRAM write data
        .o_rdata             ( w_sram_rdat      ), // [DW] SRAM read data
        .o_rdata_valid       ( w_sram_rdat_val  ), // [ 1] SRAM read data valid signal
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
        .PATTERN_ADDR        ( 24'h00_0000      ), // Initial pattern address for the SRAM BIST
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
        .o_req               ( w_bist_req       ), // [ 1] Request signal for SRAM BIST
        .o_wr_en             ( w_bist_wr_en     ), // [ 1] Write enable signal for SRAM
        .o_addr              ( w_bist_addr      ), // [24] Address for SRAM access
        .o_byte_en           ( w_bist_byte_en   ), // [ 4] Byte enable signal for SRAM
        .o_wdata             ( w_bist_wdata     ), // [32] Data to be written to SRAM
        .i_rdata             ( w_sram_rdat      ), // [32] Data read from SRAM
        .i_rdata_valid       ( w_sram_rdat_val  ), // [ 1] Indicates valid read data from SRAM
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
        .i_addr              ( w_sysace_adr     ), // [ 7] Address for SYSACE transactions
        .i_wdata             ( w_sysace_wdat    ), // [16] Data to be written for SYSACE transactions
        .o_rdata             ( w_sysace_rdat    ), // [16] Data read from SYSACE transactions
        .o_rdata_valid       ( w_sysace_rdat_val), // [ 1] Indicates that the read data is valid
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
        .o_addr              ( w_sysace_adr     ), // [16] SYSACE BIST address
        .o_wdata             ( w_sysace_wdat    ), // [16] SYSACE BIST write data
        .i_rdata             ( w_sysace_rdat    ), // [16] SYSACE BIST read data
        .i_rdata_valid       ( w_sysace_rdat_val), // [ 1] SYSACE BIST read data valid signal
        .i_busy              ( w_sysace_busy    ), // [ 1] SYSACE BIST busy signal
        .o_done              ( w_sysace_done    ), // [ 1] SYSACE BIST done signal
        .o_version           ( w_sysace_ver     ), // [ 1] SYSACE BIST version
        .o_device_detect     ( w_sysace_dev_detect ), // [ 1] SYSACE BIST device detect signal
        .o_cf_present        ( w_sysace_cf_present ), // [ 1] SYSACE BIST CF present signal
        .o_read_pass         ( w_sysace_rd_pass ), // [ 1] SYSACE BIST read pass signal
        .o_fail              ( w_sysace_fail    )); // [ 1] SYSACE BIST fail signal

    // DVI pixel clock: 100 MHz i_clk -> ~25 MHz (CLKFX_MULTIPLY=2,
    // CLKFX_DIVIDE=8) via DCM_ADV. Not an exact 25.175 MHz (640x480's
    // nominal rate) - DCM_ADV's CLKFX ratio is an integer M/D pair and
    // 25.175 MHz has no small-integer ratio to 100 MHz; ~0.7% off is within
    // what DVI monitors commonly tolerate for a Gate 7 bring-up pattern.
    // i_clk feeds CLKIN directly (no separate IBUFG instantiated here) -
    // ml505.xst's "Add IO Buffers: YES" already inserts the input buffer on
    // the top-level i_clk port, which is what every other use of i_clk in
    // this design already relies on (confirmed meeting timing via `make
    // bit`); adding a second, explicit IBUFG here would double-buffer it.
    DCM_ADV
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLKFX_MULTIPLY      ( 2                ), // 100 MHz * 2 / 8 = 25 MHz
        .CLKFX_DIVIDE        ( 8                ), //
        .CLKIN_PERIOD        ( 10.0             )) // 100 MHz input period, ns
    u_dvi_dcm                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks                                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .CLKIN               ( i_clk            ), // [ 1] 100 MHz board clock
        .CLKFB               ( w_dcm_clkfb      ), // [ 1] Feedback (BUFG'd CLK0)
        .CLK0                ( w_dcm_clk0       ), // [ 1] 100 MHz output (feeds CLKFB via BUFG)
        .CLKFX                ( w_dcm_clkfx      ), // [ 1] ~25 MHz output (feeds clk_pixel via BUFG)
        .RST                 ( ~i_rst_n         ), // [ 1] Reset (active-high; raw button, not w_rst_n - avoids a reset/clock ordering loop)
        .LOCKED               ( w_dcm_locked     ), // [ 1] Locked status
        //-----------------------------------------//------------------------------------
        // Unused outputs                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .CLK180              (                  ),
        .CLK270              (                  ),
        .CLK2X               (                  ),
        .CLK2X180            (                  ),
        .CLK90               (                  ),
        .CLKDV               (                  ),
        .CLKFX180            (                  ),
        .DO                  (                  ),
        .DRDY                (                  ),
        .PSDONE              (                  ),
        //-----------------------------------------//------------------------------------
        // Unused inputs (dynamic reconfig / phase-shift - tied off)       //
        //-----------------------------------------//------------------------------------
        .DADDR               ( 7'b0             ),
        .DCLK                ( 1'b0             ),
        .DEN                  ( 1'b0             ),
        .DI                  ( 16'b0            ),
        .DWE                  ( 1'b0             ),
        .PSCLK                ( 1'b0             ),
        .PSEN                 ( 1'b0             ),
        .PSINCDEC             ( 1'b0             ));

    BUFG u_dvi_clkfb_bufg (.I(w_dcm_clk0), .O(w_dcm_clkfb));
    BUFG u_dvi_clkpixel_bufg (.I(w_dcm_clkfx), .O(w_clk_pixel));

    ch7301c_dvi_tx
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .TECHNOLOGY          ( "VIRTEX5"        )) // Real ODDR primitives - this is real Virtex-5 silicon
    u_dvi_tx                                       //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk_pixel           ( w_clk_pixel      ), // [ 1] ~25 MHz pixel clock
        .rst_n               ( w_rst_n & w_dcm_locked ), // [ 1] Held in reset until the DCM locks
        //-----------------------------------------//------------------------------------
        // Pixel input                             // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .red_i               ( r_dvi_red        ), // [ 6] Red channel (test pattern)
        .green_i             ( r_dvi_green      ), // [ 6] Green channel (test pattern)
        .blue_i              ( r_dvi_blue       ), // [ 6] Blue channel (test pattern)
        //-----------------------------------------//------------------------------------
        // I2C init control                        // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_start_init        ( r_dvi_start_init ), // [ 1] Run the CH7301C power-up sequence once
        .o_init_done         ( w_dvi_init_done  ), // [ 1] CH7301C configured and ready
        .o_init_bus_err      ( w_dvi_init_bus_err ), // [ 1] I2C bus error during init
        //-----------------------------------------//------------------------------------
        // CH7301C parallel interface              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .dvi_clk_p           ( dvi_clk_p        ), // [ 1] Differential pixel clock+
        .dvi_clk_n           ( dvi_clk_n        ), // [ 1] Differential pixel clock-
        .dvi_data            ( dvi_data         ), // [12] DDR video data bus
        .dvi_hsync           ( dvi_hsync        ), // [ 1] HSync to the chip
        .dvi_vsync           ( dvi_vsync        ), // [ 1] VSync to the chip
        .dvi_de              ( dvi_de           ), // [ 1] DataEnable to the chip
        //-----------------------------------------//------------------------------------
        // Timing (drives the test-pattern generator above)                //
        //-----------------------------------------//------------------------------------
        .h_count             ( w_dvi_h_count    ), // [11] Horizontal pixel counter
        .v_count             ( w_dvi_v_count    ), // [11] Vertical line counter (unused)
        .active_video        ( w_dvi_active_video ), // [ 1] Active display area (unused directly)
        //-----------------------------------------//------------------------------------
        // CH7301C I2C control bus                 // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .dvi_scl_oen         ( w_dvi_scl_oen    ), // [ 1] SCL drive
        .dvi_scl_in          ( dvi_scl          ), // [ 1] SCL bus value
        .dvi_sda_oen         ( w_dvi_sda_oen    ), // [ 1] SDA drive
        .dvi_sda_in          ( dvi_sda          ));// [ 1] SDA bus value

endmodule : fpga_top
`default_nettype wire
