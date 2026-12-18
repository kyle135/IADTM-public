// Author: Kyle D. Gilsdorf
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
// pairs), driven here by this board's ip/ch7301c's ch7301c_dvi_tx.
// A DCM_ADV divides the 100 MHz oscillator by 4 (CLKDV) for a 25 MHz pixel
// clock (640x480's nominal 25.175 MHz is 0.7% higher, within typical monitor
// tolerance); a second DCM makes the 10 MHz system clock i_clk. An 8-band horizontal color-bar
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
    input  wire       i_clk_100,            // 100 MHz board oscillator (DCM input only)
    input  wire       i_rst_n,              // reset push-button, active-low
    //--------------------------------------//-------------------------------------------
    // Buttons                              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [4:0] i_btn,                  // push-buttons (ML505 has 5)
    //--------------------------------------//-------------------------------------------
    // Switches                             // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [7:0] i_sw,                   // DIP switches
    //--------------------------------------//-------------------------------------------
    // LEDs                                 // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [7:0] o_led,                  // LEDs
    output wire [4:0] o_led_pos,               // "LED Positions" bank (separate 5-LED group)
    //--------------------------------------//-------------------------------------------
    // Character LCD (4-bit, through the XC95144XL level shifter)
    //--------------------------------------//-------------------------------------------
    output wire [3:0] o_lcd_db,               // DB7-DB4
    output wire       o_lcd_rs,               // Register select
    output wire       o_lcd_rw,               // Read/write
    output wire       o_lcd_e,                // Enable
    //--------------------------------------//-------------------------------------------
    // PS/2 port 2 (keyboard)               // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       i_ps2_clk,              // PS/2 clock
    input  wire       i_ps2_data,             // PS/2 data
    //--------------------------------------//-------------------------------------------
    // RS232 UART #1                        // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire       o_uart1_tx,             // FPGA TX -> RS232 #1
    input  wire       i_uart1_rx,             // RS232 #1 -> FPGA RX
    //--------------------------------------//-------------------------------------------
    // RS232 UART #2                        // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire       o_uart2_tx,             // FPGA TX -> RS232 #2
    input  wire       i_uart2_rx,             // RS232 #2 -> FPGA RX
    //--------------------------------------//-------------------------------------------
    // IIC EEPROM                           // Descriptions
    //--------------------------------------//-------------------------------------------
    inout  wire       t_iic_scl,              // I2C serial clock
    inout  wire       t_iic_sda,              // I2C serial data
    //--------------------------------------//-----------------------------------------
    // ZBT SRAM                             // Descriptions
    //--------------------------------------//-----------------------------------------
    output wire [30:7]  o_sram_a,             // Address bus
    output wire         o_sram_cen,           // Chip enable, active-low 
    output wire         o_sram_oen,           // Output enable, active-low
    output wire         o_sram_wen,           // Write enable, active-low
    output wire [3:0]   o_sram_ben,           // Byte enable, active-low
    output wire         o_sram_adv_ldn,       // Address advance/load, active-low
    inout  wire [31:0]  t_sram_dq,            // Bidirectional data bus
    output wire         o_sram_zbt_clk_out,   // SRAM clock, forwarded from w_clk
    input  wire         i_sram_zbt_clk_fb,    // SRAM clock feedback (net bound in ml505.ucf; not yet used, see README)
    //--------------------------------------//-------------------------------------------
    // SysACE CompactFlash (MPU interface)  // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [6:0]   o_sysace_mpa,         // Register address
    output wire         o_sysace_clk,         // Bus clock, forwarded from w_clk
    input  wire         i_sysace_mpirq,       // Interrupt request (net bound in ml505.ucf; not yet used)
    output wire         o_sysace_cen,         // Chip enable, active-low
    output wire         o_sysace_oen,         // Output enable, active-low
    output wire         o_sysace_wen,         // Write enable, active-low
    inout  wire [15:0]  t_sysace_mpd,         // Bidirectional data bus
    //--------------------------------------//-------------------------------------------
    // DVI (Chrontel CH7301C)               // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire         o_dvi_reset_n,        // CH7301C hardware reset, active-low
    output wire         o_dvi_clk_p,          // Differential pixel clock+
    output wire         o_dvi_clk_n,          // Differential pixel clock-
    output wire [11:0]  o_dvi_data,           // 12-bit DDR video data bus
    output wire         o_dvi_hsync,          // HSync to the chip
    output wire         o_dvi_vsync,          // VSync to the chip
    output wire         o_dvi_de,             // DataEnable to the chip
    input  wire         i_dvi_gpio1,          // CH7301C GPIO1 (hotplug/interrupt; not used yet, sunk)
    inout  wire         t_dvi_scl,            // Video I2C clock (separate bus from t_iic_scl's EEPROM bus)
    inout  wire         t_dvi_sda,            // Video I2C data
    //------------------------------------------//---------------------------------------
    // DDR2 SODIMM (ml505_ddr2_probe)          // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [12:0]  o_ddr2_a,             // Address
    output wire [1:0]   o_ddr2_ba,            // Bank address
    output wire         o_ddr2_ras_n,         // Row address strobe
    output wire         o_ddr2_cas_n,         // Column address strobe
    output wire         o_ddr2_we_n,          // Write enable
    output wire         o_ddr2_cs_n,          // Chip select (rank 0)
    output wire         o_ddr2_cke,           // Clock enable
    output wire         o_ddr2_odt,           // On-die termination
    output wire [1:0]   o_ddr2_clk,           // CK0, CK1
    output wire [1:0]   o_ddr2_clk_n,         //
    output wire [7:0]   o_ddr2_dm,            // Data mask
    inout  wire [63:0]  t_ddr2_dq,            // Data
    inout  wire [7:0]   t_ddr2_dqs,           // Data strobe
    inout  wire [7:0]   t_ddr2_dqs_n,         //
    //----------------------------------------//-----------------------------------------
    // PCI Express x1 edge connector (P21)     // Descriptions
    //----------------------------------------//-----------------------------------------
    input  wire         i_pcie_clk_p,         // 100 MHz reference clock from the slot
    input  wire         i_pcie_clk_n,         //
    input  wire         i_pcie_rxp,           // Lane 0 receive
    input  wire         i_pcie_rxn,           //
    output wire         o_pcie_txp,           // Lane 0 transmit
    output wire         o_pcie_txn            //
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    // DVI CH7301C init: a one-shot start pulse once the pixel-clock DCM locks.
    typedef enum logic [2:0] {
        DVI_INIT_WAIT_LOCK = 3'd0,              // Waiting for the DCM
        DVI_INIT_PULSE     = 3'd1,              // Start pulse sent
        DVI_INIT_DONE      = 3'd2               // Parked
    } dvi_init_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Reset and heartbeat logic            //-------------------------------------------
    wire        w_rst_n;                    // Synchronized active-low reset
    reg  [1:0]  r_rst_n_sync = 2'b00;       // Reset synchronizer (power-up 0: see RESET_SYNC)
    reg  [24:0] r_heartbeat_cnt;            // Heartbeat counter (LED7 blink, ~0.75 Hz at 25 MHz)
    wire [4:0]  w_btn_clean;                // Debounced push-buttons
    // SysACE bus clock (derived from w_clk)//-------------------------------------------
    reg  [1:0]  r_sysace_clk_div;           // SysACE clock divider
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
    // The bus above (w_cpu_d_*) is ml505_ahb_arb2's output: the CPU's data port
    // (w_core_d_*) shares it with the PCIe endpoint (w_pcie_*).
    wire        w_core_d_HSEL, w_core_d_HWRITE, w_core_d_HREADY;
    wire [2:0]  w_core_d_HSIZE;
    wire [1:0]  w_core_d_HTRANS;
    wire [3:0]  w_core_d_HPROT;
    wire [31:0] w_core_d_HADDR, w_core_d_HWDATA, w_core_d_HRDATA;
    wire        w_pcie_req, w_pcie_wr, w_pcie_done;
    wire [2:0]  w_pcie_size;
    wire [31:0] w_pcie_adr, w_pcie_wdata, w_pcie_rdata;
    wire [127:0] w_pcie_status;
    wire [95:0]  w_pcie_clk_status;           // PCIe endpoint diagnostics
    // Instruction/data address decode
    wire        w_i_bootrom_sel;             // Instruction port targets the boot ROM window
    wire        w_d_bootrom_sel;             // Data port targets the boot ROM window
    wire        w_d_periph_sel;              // Data port targets the peripheral window
    reg         r_i_bootrom_dphase;          // Instruction data phase belongs to the boot ROM
    reg         r_d_bootrom_dphase;          // Data data phase belongs to the boot ROM
    reg         r_d_periph_dphase;           // Data data phase belongs to the APB bridge
    wire        w_d_fb_sel;                  // Data port targets the framebuffer window
    reg         r_d_fb_dphase;               // Data data phase belongs to the framebuffer
    reg         r_d_ddr2_dphase;             // Data data phase belongs to the DDR2 bridge
    wire        w_d_ddr2_sel;                // Data address phase selects the DDR2
    wire [31:0] w_ddr2_HRDATA;               // DDR2 bridge read data
    wire        w_ddr2_HREADY;               // DDR2 bridge HREADYOUT
    wire        w_ddr2_req;                  // Bridge -> controller: start an access (clk0)
    wire        w_ddr2_req_wr;            // Its fields
    wire [27:0] w_ddr2_req_adr;             //
    wire [31:0] w_ddr2_req_wdata;            //
    wire [3:0]  w_ddr2_req_be;               //
    wire        w_ddr2_ack;                  // Controller -> bridge: access finished (clk0)
    wire [31:0] w_ddr2_rdata;                // Controller read data
    wire [31:0] w_fb_HRDATA;                 // Framebuffer read data (always 0)
    wire        w_fb_HREADY;                 // Framebuffer ready (always 1)
    wire [5:0]  w_fb_red, w_fb_green, w_fb_blue; // Framebuffer pixel (pixel clock domain)
    wire        w_fb_enable;                 // Show the framebuffer (pixel clock domain)
    // Boot ROM: one copy per CPU port, so code can read its own constants
    wire [31:0] w_bootrom_HRDATA;            // Instruction-port boot ROM read data
    wire        w_bootrom_HREADY;            // Instruction-port boot ROM ready (always 1)
    wire [31:0] w_d_bootrom_HRDATA;          // Data-port boot ROM read data
    wire        w_d_bootrom_HREADY;          // Data-port boot ROM ready (always 1)
    wire        w_cpu_rst_n;                 // CPU reset: held until the SRAM BIST finishes
    wire        w_ej_tck_raw;                // EJTAG TCK from the tunnel (a register)
    wire        w_ej_tck;                    // EJTAG TCK on a global buffer
    wire        w_ej_tms;                    // EJTAG TMS
    wire        w_ej_tdi;                    // EJTAG TDI
    wire        w_ej_trst_n;                 // EJTAG TRST*
    wire        w_ej_srst;                   // SRST from the probe: resets the CPU
    wire        w_ej_tdo;                    // EJTAG TDO
    wire        w_ej_tdo_oe;                 // EJTAG TDO driven
    reg         r_cpu_run;                   // SRAM BIST done: the CPU owns the SRAM
    wire [511:0] w_mailbox;                  // Firmware mailbox words (APB slot 3)
    wire [511:0] w_mailbox2;                 // Firmware mailbox words (APB slot 6)
    reg  [31:0] r_dbg_i_adr;                // Last accepted instruction-port address
    reg  [31:0] r_dbg_d_adr;                // Last accepted data-port address
    reg         r_dbg_d_wr;               // ... and whether it was a write
    reg  [15:0] r_dbg_d_count;               // Accepted data-port transfers (wraps)
    reg  [7:0]  r_dbg_vec_count;             // Fetches of the reset vector 0x1FC0_0000 (saturates)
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
    wire [23:0] w_arb_adr;                  // Arbiter -> SRAM mux: address
    wire [3:0]  w_arb_byte_en;                // Arbiter -> SRAM mux: byte enable
    wire [31:0] w_arb_wdata;                  // Arbiter -> SRAM mux: write data
    // BIST/CPU SRAM mode select (sram_walking_bist until it finishes, then the CPU)
    wire        w_cpu_sram_mode;             // 1 = the CPU owns the SRAM (after the BIST)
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
    wire [23:0] w_bist_adr;                 // BIST address (zero-extended from w_bist_word_adr)
    wire [17:0] w_bist_word_adr;            // BIST word address: the 1 MB SRAM is 256K x 32
    wire [23:0] w_sram_word_a;               // Word address on the pins, before the board pin remap
    // SRAM IOB registers (see the SRAM I/O timing note below). XST merges
    // identical registers, which leaves one DQ tristate flip-flop driving all
    // 32 pins from the fabric (no IOB packing, placement-dependent turnaround),
    // so these keep every bit and ask for IOB placement.
    (* IOB = "TRUE" *)                                 reg  [23:0] r_sram_word_a; // Address
    (* IOB = "TRUE" *)                                 reg         r_sram_cen;    // Chip select (active low)
    (* IOB = "TRUE" *)                                 reg         r_sram_oen;    // Output enable (active low)
    (* IOB = "TRUE" *)                                 reg         r_sram_wen;    // Write enable (active low)
    (* IOB = "TRUE", equivalent_register_removal = "no" *) reg [3:0]  r_sram_ben;    // Byte write enables (active low)
    (* IOB = "TRUE" *)                                 reg         r_sram_adv;    // ADV/LD# (active low)
    // No reset on the DQ data and tristate flip-flops (power-on value: bus
    // released): with an asynchronous clear on one and a preset on the other, MAP
    // left both in the fabric.
    (* IOB = "TRUE" *)                                 reg  [31:0] r_sram_dq    = 32'd0;          // Write data
    (* IOB = "TRUE", equivalent_register_removal = "no" *) reg [31:0] r_sram_dq_tn = 32'hFFFF_FFFF;  // DQ tristate, one per bit (1 = released)
    // Read capture: an IDDR per DQ bit samples both edges; w_sram_cfg[1:0] picks
    // the sample point and the fabric registers below line every choice up so
    // the controller (READ_LATENCY 4) takes it at the same edge.
    wire [31:0] w_dq_rise;                   // IDDR Q1: DQ at each rising edge
    wire [31:0] w_dq_fall;                   // IDDR Q2: DQ at each falling edge
    reg  [31:0] r_dq_fall_d1;                // Falling sample, at the next rising edge
    reg  [31:0] r_dq_fall_d2;                // ... one cycle later
    reg  [31:0] r_dq_rise_d1;                // Rising sample, one cycle later
    wire [31:0] w_sram_dq_in;                // Selected read data for the controller
    wire [7:0]  w_sram_cfg;                  // JTAG configuration: [1:0] read sample, [2] clock inverted
    // zbt_sram_controller pin-side outputs (reach the pins while the probe is idle)
    wire [23:0] w_ctl_word_a;                // Controller: word address
    wire        w_ctl_cen;                   // Controller: chip select (active low)
    wire        w_ctl_oen;                   // Controller: output enable (active low)
    wire        w_ctl_wen;                   // Controller: write enable (active low)
    wire [3:0]  w_ctl_ben;                   // Controller: byte enables (active low)
    wire        w_ctl_adv;                   // Controller: ADV/LD# (active low)
    wire [31:0] w_ctl_dq_out;                // Controller: write data
    wire        w_ctl_dq_oe;                 // Controller: drive DQ
    // ml505_sram_probe (owns the SRAM pins while w_probe_active)
    wire        w_probe_active;              // Probe owns the SRAM pins
    wire        w_probe_done;                // Probe finished
    wire [383:0] w_probe_samples;            // Probe DQ samples
    wire        w_probe_clk;                 // Probe SRAM clock level
    wire [23:0] w_probe_word_a;              // Probe word address
    wire        w_probe_cen;                 // Probe chip select (active low)
    wire        w_probe_oen;                 // Probe output enable (active low)
    wire        w_probe_wen;                 // Probe write enable (active low)
    wire [3:0]  w_probe_ben;                 // Probe byte enables (active low)
    wire [31:0] w_probe_dq_out;              // Probe write data
    wire        w_probe_dq_oe;               // Probe drives DQ
    // JTAG USER1 debug register
    wire        w_dbg_cmd;                   // A JTAG scan wrote 0xA5: rerun probe and BIST
    wire [1759:0] w_dbg_status;              // Debug register contents
    reg         r_bist_run;                  // Releases sram_walking_bist once the probe is done
    wire        w_bist_rst_n;                // sram_walking_bist reset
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
    // System clock: w_clk is 25 MHz, CLKDV of u_sys_dcm (100 MHz / 4). The
    // design had never been timed (the UCF's PERIOD named a timing group no net
    // belonged to), and at 100 MHz the CPU and the SRAM interface failed from
    // build to build. With the clock constrained and the FPU's paths given their
    // 25 cycles (ml505.ucf), the design closes timing at 25 MHz.
    wire        w_clk;                      // 25 MHz system clock (BUFG'd CLKDV)
    wire        w_dcm_clkdv;                // System DCM CLKDV (raw, pre-BUFG)
    wire        w_sys_dcm_clk0;             // System DCM CLK0 (raw, pre-BUFG)
    wire        w_sys_dcm_clkfb;            // System DCM feedback (BUFG'd CLK0)
    wire        w_sys_dcm_locked;           // System DCM locked
    // DDR2 clocks and probe                //-------------------------------------------
    wire        w_ddr2_pll_fb;              // PLL feedback
    wire        w_ddr2_pll_clk0;            // PLL 150 MHz (raw)
    wire        w_ddr2_pll_clk270;          // PLL 150 MHz, 270 degrees (raw)
    wire        w_ddr2_pll_clk200;          // PLL 200 MHz (raw)
    wire        w_ddr2_pll_locked;          // PLL locked
    wire        w_ddr2_clk0;                // 150 MHz DDR2 clock (BUFG)
    wire        w_ddr2_clk270;              // 150 MHz, 270 degrees (BUFG)
    wire        w_ddr2_clk200;              // 200 MHz IDELAYCTRL reference (BUFG)
    wire        w_ddr2_rst_n;               // DDR2 probe reset (asynchronous)
    wire        w_ddr2_run;                 // JTAG USER2: run the probe
    wire [63:0] w_ddr2_cfg;                 // JTAG USER2: probe configuration
    wire [1535:0] w_ddr2_status;            // JTAG USER2: controller status
    wire        w_ddr2_jop;                 // JTAG USER2: one DDR2 access
    wire [63:0] w_ddr2_jop_data;            // Its address, write flag and data
    // DVI pixel clock generation (100 MHz i_clk_100 -> 25 MHz clk_pixel, DCM_ADV CLKDV / 4)
    wire        w_dcm_clkfb;                // DCM feedback (BUFG'd CLK0)
    wire        w_dcm_clk0;                 // DCM CLK0 (raw, pre-BUFG)
    wire        w_dcm_clkfx;                // DCM CLKFX (raw, pre-BUFG)
    wire        w_dcm_locked;               // DCM locked status
    wire        w_clk_pixel;                // ~25 MHz pixel clock (BUFG'd CLKFX)
    // DVI (ch7301c_dvi_tx) signals
    dvi_init_t  r_dvi_init_state;           // One-shot I2C-init pulse generator
    reg  [1:0]  r_pix_rst_sync = 2'b00;     // w_rst_n onto the pixel clock
    wire        w_pix_rst_n;                // Pixel-domain synchronous reset
    reg  [1:0]  r_ddr2_rst_sync = 2'b00;    // w_ddr2_rst_n onto the DDR2 clock
    wire        w_ddr2_rst0_n;              // DDR2-domain synchronous reset
    reg         r_dvi_start_init;           // 1-cycle pulse into ch7301c_dvi_tx
    wire        w_dvi_init_done;            // CH7301C init sequence complete
    wire        w_dvi_init_bus_err;         // I2C bus error during CH7301C init
    wire        w_dvi_scl_oen;              // Video I2C SCL drive
    wire        w_dvi_sda_oen;              // Video I2C SDA drive
    wire [10:0] w_dvi_h_count;              // DVI timing: horizontal pixel counter
    wire [10:0] w_dvi_v_count;              // DVI timing: vertical line counter (unused)
    wire        w_dvi_active_video;         // DVI timing: active display area (unused directly)
    reg  [5:0]  r_dvi_red;                  // Test-pattern generator output
    reg  [5:0]  r_dvi_green;                //
    reg  [5:0]  r_dvi_blue;                 //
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
    assign w_rst_n       = r_rst_n_sync[1];
    assign w_pix_rst_n   = r_pix_rst_sync[1];
    assign w_ddr2_rst0_n = r_ddr2_rst_sync[1];
    assign w_ddr2_rst_n = i_rst_n & w_ddr2_pll_locked;

    // ZBT SRAM I/O timing. Every SRAM output is registered in its IOB (map -pr b),
    // so all leave the FPGA a fixed clock-to-out after the w_clk rising edge, and
    // the SRAM clock is w_clk inverted (ODDR D1 = 0, D2 = 1): the SRAM samples
    // half a cycle after its inputs change, with about 4.5 ns of setup and 5.5 ns
    // of hold at 100 MHz, independent of placement. A command the controller
    // presents in cycle n is registered at the edge ending it and taken by the
    // SRAM half a cycle later; write data follows two SRAM edges later, as
    // before (WRITE_LATENCY 2). Read data is valid at the FPGA pins roughly
    // 3-11 ns after the rising edge two cycles on, so it is captured in an IOB
    // register on the falling edge (w_sram_cfg selects the sample; see below) and the controller takes it
    // at the next rising edge (READ_LATENCY 3). While the probe runs, both ODDR
    // halves carry its slow clock level instead.
    // w_sram_cfg (JTAG 0xA6, reset 0x05) chooses the timing on the board:
    //   [1:0] read sample for a read registered at edge n, all delivered to the
    //         controller for the edge n + 4: 0 falling n+1.5, 1 rising n+2,
    //         2 falling n+2.5, 3 rising n+3;
    //   [2]   1 = SRAM clock inverted (samples mid-cycle), 0 = in phase.
    // At 100 MHz (untimed fabric) only 0x07 passed on the board; at 10 MHz 0x05
    // and 0x07 pass. At 25 MHz the read data is estimated valid from about 12 ns
    // before to 25 ns after edge n+2, so 0x05 (inverted clock, rising n+2
    // sample) is the reset value; sweep with ml505_sram_sweep.py to confirm.
    ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_sram_clk_oddr
    (   .Q  ( o_sram_zbt_clk_out ), .C ( w_clk ), .CE ( 1'b1 ), .R ( 1'b0 ), .S ( 1'b0 ),
        .D1 ( w_probe_active ? w_probe_clk : ~w_sram_cfg[2] ),
        .D2 ( w_probe_active ? w_probe_clk :  w_sram_cfg[2] ));
    assign w_sram_dq_in = (w_sram_cfg[1:0] == 2'd0) ? r_dq_fall_d2 :
                          (w_sram_cfg[1:0] == 2'd1) ? r_dq_rise_d1 :
                          (w_sram_cfg[1:0] == 2'd2) ? r_dq_fall_d1 : w_dq_rise;
    assign w_sram_word_a = r_sram_word_a;
    assign o_sram_cen      = r_sram_cen;
    assign o_sram_oen      = r_sram_oen;
    assign o_sram_wen      = r_sram_wen;
    assign o_sram_ben      = r_sram_ben;
    assign o_sram_adv_ldn  = r_sram_adv;
    assign w_bist_rst_n  = w_rst_n & r_bist_run;
    // JTAG debug register: [383:0] probe samples (sample 0 in [31:0]),
    // [384] probe done, [385] BIST done, [386] pattern pass, [387] pattern
    // fail, [388] walk pass, [389] walk fail, [390] CPU owns the SRAM,
    // [422:391] last instruction-port address, [454:423] last data-port
    // address, [455] it was a write, [471:456] data-port transfer count,
    // [479:472] reset-vector fetches, [480] CPU reset released, [481] d HSEL,
    // [482] d HTRANS[1], [483] d HREADY, [484] i HREADY, [487:485] data-phase
    // selects {i ROM, d ROM, d APB}, [495:488] SRAM timing configuration,
    // [511:496] 0x5A3C, [1023:512] mailbox words 0-15 (word n at 512 + 32n).
    // [1535:1024] mailbox 2 words 0-15 (word n at 1024 + 32n); [1663:1536] the
    // PCIe endpoint status (ml505_pcie o_status); [1759:1664] its diagnostics
    // (o_clk_status).
    assign w_dbg_status = {w_pcie_clk_status, w_pcie_status, w_mailbox2, w_mailbox, 16'h5A3C, w_sram_cfg,
                           r_i_bootrom_dphase, r_d_bootrom_dphase, r_d_periph_dphase,
                           w_cpu_i_HREADY, w_cpu_d_HREADY, w_cpu_d_HTRANS[1], w_cpu_d_HSEL, w_cpu_rst_n,
                           r_dbg_vec_count, r_dbg_d_count, r_dbg_d_wr,
                           r_dbg_d_adr, r_dbg_i_adr, w_cpu_sram_mode,
                           w_walk_fail, w_walk_pass, w_pattern_fail, w_pattern_pass,
                           w_sram_bist_done, w_probe_done, w_probe_samples};
    // Address pins: o_sram_a[30:7] keep the EDK board file's IBM-style indices,
    // so o_sram_a[30] is board line A0 and o_sram_a[7] is A23. EDK drives A0 with
    // byte-address bit 1 (emc_addr[30]), so a 32-bit word address bit k goes
    // on board line A(k+1), o_sram_a[29-k]; A0 only matters to the 16-bit flash.
    // The SRAM (1 MB, 256K x 32) uses A1..A18. The data bus is reversed the
    // same way (t_sram_dq[0] is board D31), which a RAM does not notice, and
    // o_sram_ben[3] gates t_sram_dq[31:24], so the byte lanes match.
    assign o_sram_a = {1'b0,
                     w_sram_word_a[ 0], w_sram_word_a[ 1], w_sram_word_a[ 2], w_sram_word_a[ 3],
                     w_sram_word_a[ 4], w_sram_word_a[ 5], w_sram_word_a[ 6], w_sram_word_a[ 7],
                     w_sram_word_a[ 8], w_sram_word_a[ 9], w_sram_word_a[10], w_sram_word_a[11],
                     w_sram_word_a[12], w_sram_word_a[13], w_sram_word_a[14], w_sram_word_a[15],
                     w_sram_word_a[16], w_sram_word_a[17], w_sram_word_a[18], w_sram_word_a[19],
                     w_sram_word_a[20], w_sram_word_a[21], w_sram_word_a[22]};
    assign w_bist_adr = {6'd0, w_bist_word_adr};
    assign w_sram_dq_out = w_probe_active ? w_probe_dq_out : w_ctl_dq_out;
    assign w_sram_dq_oe  = w_probe_active ? w_probe_dq_oe  : w_ctl_dq_oe;
    // One tristate register per DQ bit, active low, so each packs into its IOB.
    assign t_sram_dq       = {r_sram_dq_tn[31] ? 1'bz : r_sram_dq[31], r_sram_dq_tn[30] ? 1'bz : r_sram_dq[30],
                            r_sram_dq_tn[29] ? 1'bz : r_sram_dq[29], r_sram_dq_tn[28] ? 1'bz : r_sram_dq[28],
                            r_sram_dq_tn[27] ? 1'bz : r_sram_dq[27], r_sram_dq_tn[26] ? 1'bz : r_sram_dq[26],
                            r_sram_dq_tn[25] ? 1'bz : r_sram_dq[25], r_sram_dq_tn[24] ? 1'bz : r_sram_dq[24],
                            r_sram_dq_tn[23] ? 1'bz : r_sram_dq[23], r_sram_dq_tn[22] ? 1'bz : r_sram_dq[22],
                            r_sram_dq_tn[21] ? 1'bz : r_sram_dq[21], r_sram_dq_tn[20] ? 1'bz : r_sram_dq[20],
                            r_sram_dq_tn[19] ? 1'bz : r_sram_dq[19], r_sram_dq_tn[18] ? 1'bz : r_sram_dq[18],
                            r_sram_dq_tn[17] ? 1'bz : r_sram_dq[17], r_sram_dq_tn[16] ? 1'bz : r_sram_dq[16],
                            r_sram_dq_tn[15] ? 1'bz : r_sram_dq[15], r_sram_dq_tn[14] ? 1'bz : r_sram_dq[14],
                            r_sram_dq_tn[13] ? 1'bz : r_sram_dq[13], r_sram_dq_tn[12] ? 1'bz : r_sram_dq[12],
                            r_sram_dq_tn[11] ? 1'bz : r_sram_dq[11], r_sram_dq_tn[10] ? 1'bz : r_sram_dq[10],
                            r_sram_dq_tn[ 9] ? 1'bz : r_sram_dq[ 9], r_sram_dq_tn[ 8] ? 1'bz : r_sram_dq[ 8],
                            r_sram_dq_tn[ 7] ? 1'bz : r_sram_dq[ 7], r_sram_dq_tn[ 6] ? 1'bz : r_sram_dq[ 6],
                            r_sram_dq_tn[ 5] ? 1'bz : r_sram_dq[ 5], r_sram_dq_tn[ 4] ? 1'bz : r_sram_dq[ 4],
                            r_sram_dq_tn[ 3] ? 1'bz : r_sram_dq[ 3], r_sram_dq_tn[ 2] ? 1'bz : r_sram_dq[ 2],
                            r_sram_dq_tn[ 1] ? 1'bz : r_sram_dq[ 1], r_sram_dq_tn[ 0] ? 1'bz : r_sram_dq[ 0]};

    // SRAM IOB registers: outputs on the rising edge, read data on the falling edge.
    always_ff @(posedge w_clk) begin : SRAM_IOB_OUT
        if (!w_rst_n) begin
            r_sram_word_a <= 24'd0;
            r_sram_cen    <= 1'b1;
            r_sram_oen    <= 1'b1;
            r_sram_wen    <= 1'b1;
            r_sram_ben    <= 4'hF;
            r_sram_adv    <= 1'b0;
        end
        else begin
            r_sram_word_a <= w_probe_active ? w_probe_word_a : w_ctl_word_a;
            r_sram_cen    <= w_probe_active ? w_probe_cen    : w_ctl_cen;
            r_sram_oen    <= w_probe_active ? w_probe_oen    : w_ctl_oen;
            r_sram_wen    <= w_probe_active ? w_probe_wen    : w_ctl_wen;
            r_sram_ben    <= w_probe_active ? w_probe_ben    : w_ctl_ben;
            r_sram_adv    <= w_probe_active ? 1'b0           : w_ctl_adv;
        end
    end : SRAM_IOB_OUT

    // SRAM DQ output and tri-state IOB registers. No reset: they follow the
    // controller's outputs, which are reset, one cycle later.
    always_ff @(posedge w_clk) begin : SRAM_IOB_DQ
        r_sram_dq    <= w_sram_dq_out;
        r_sram_dq_tn <= {32{~w_sram_dq_oe}};
    end : SRAM_IOB_DQ

    // One IDDR per DQ bit, unrolled: XST 14.7 rejects the localparam sv2v puts
    // inside a genvar generate-for (see the README's CPU integration notes).
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_00 (.Q1(w_dq_rise[ 0]), .Q2(w_dq_fall[ 0]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 0]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_01 (.Q1(w_dq_rise[ 1]), .Q2(w_dq_fall[ 1]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 1]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_02 (.Q1(w_dq_rise[ 2]), .Q2(w_dq_fall[ 2]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 2]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_03 (.Q1(w_dq_rise[ 3]), .Q2(w_dq_fall[ 3]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 3]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_04 (.Q1(w_dq_rise[ 4]), .Q2(w_dq_fall[ 4]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 4]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_05 (.Q1(w_dq_rise[ 5]), .Q2(w_dq_fall[ 5]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 5]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_06 (.Q1(w_dq_rise[ 6]), .Q2(w_dq_fall[ 6]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 6]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_07 (.Q1(w_dq_rise[ 7]), .Q2(w_dq_fall[ 7]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 7]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_08 (.Q1(w_dq_rise[ 8]), .Q2(w_dq_fall[ 8]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 8]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_09 (.Q1(w_dq_rise[ 9]), .Q2(w_dq_fall[ 9]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[ 9]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_10 (.Q1(w_dq_rise[10]), .Q2(w_dq_fall[10]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[10]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_11 (.Q1(w_dq_rise[11]), .Q2(w_dq_fall[11]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[11]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_12 (.Q1(w_dq_rise[12]), .Q2(w_dq_fall[12]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[12]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_13 (.Q1(w_dq_rise[13]), .Q2(w_dq_fall[13]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[13]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_14 (.Q1(w_dq_rise[14]), .Q2(w_dq_fall[14]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[14]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_15 (.Q1(w_dq_rise[15]), .Q2(w_dq_fall[15]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[15]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_16 (.Q1(w_dq_rise[16]), .Q2(w_dq_fall[16]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[16]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_17 (.Q1(w_dq_rise[17]), .Q2(w_dq_fall[17]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[17]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_18 (.Q1(w_dq_rise[18]), .Q2(w_dq_fall[18]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[18]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_19 (.Q1(w_dq_rise[19]), .Q2(w_dq_fall[19]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[19]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_20 (.Q1(w_dq_rise[20]), .Q2(w_dq_fall[20]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[20]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_21 (.Q1(w_dq_rise[21]), .Q2(w_dq_fall[21]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[21]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_22 (.Q1(w_dq_rise[22]), .Q2(w_dq_fall[22]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[22]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_23 (.Q1(w_dq_rise[23]), .Q2(w_dq_fall[23]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[23]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_24 (.Q1(w_dq_rise[24]), .Q2(w_dq_fall[24]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[24]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_25 (.Q1(w_dq_rise[25]), .Q2(w_dq_fall[25]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[25]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_26 (.Q1(w_dq_rise[26]), .Q2(w_dq_fall[26]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[26]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_27 (.Q1(w_dq_rise[27]), .Q2(w_dq_fall[27]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[27]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_28 (.Q1(w_dq_rise[28]), .Q2(w_dq_fall[28]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[28]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_29 (.Q1(w_dq_rise[29]), .Q2(w_dq_fall[29]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[29]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_30 (.Q1(w_dq_rise[30]), .Q2(w_dq_fall[30]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[30]), .R(1'b0), .S(1'b0));
    IDDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_dq_iddr_31 (.Q1(w_dq_rise[31]), .Q2(w_dq_fall[31]), .C(w_clk), .CE(1'b1), .D(t_sram_dq[31]), .R(1'b0), .S(1'b0));

    // SRAM read-data alignment. No reset: a data pipeline.
    always_ff @(posedge w_clk) begin : SRAM_READ_ALIGN
        r_dq_fall_d1 <= w_dq_fall;
        r_dq_fall_d2 <= r_dq_fall_d1;
        r_dq_rise_d1 <= w_dq_rise;
    end : SRAM_READ_ALIGN

    assign w_sysace_bus_clk = r_sysace_clk_div[1];

    // SysACE bus clock is driven by sysace_mpu_controller (direct forward of
    // w_clk, same simplification as the SRAM clock above).
    assign t_sysace_mpd  = w_sysace_mpd_oe ? w_sysace_mpd_out : {16{1'bz}};

    // CPU address decode. The 16 KB boot ROM (0x1FC0_0000-0x1FC0_3FFF) answers
    // on both ports; the data port also has the 64 KB peripheral window at
    // 0x1000_0000; everything else is SRAM. HRDATA and HREADY come from the
    // slave that owns the current data phase, registered when each address
    // phase is accepted, not from the live address.
    assign w_i_bootrom_sel = w_cpu_i_HSEL & (w_cpu_i_HADDR[31:14] == 18'h07F00);
    assign w_d_bootrom_sel = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:14] == 18'h07F00);
    assign w_d_periph_sel  = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:16] == 16'h1000);
    assign w_d_fb_sel      = w_cpu_d_HSEL & (w_cpu_d_HADDR[31:18] == 14'h0440); // 0x1100_0000-0x1103_FFFF
    // DDR2: 0x0800_0000-0x0FFF_FFFF (its first 128 MB, reachable through kseg1) and
    // 0x2000_0000-0x2FFF_FFFF (all 256 MB, through the TLB).
    assign w_d_ddr2_sel    = w_cpu_d_HSEL & ((w_cpu_d_HADDR[31:27] == 5'b0_0001) |
                                             (w_cpu_d_HADDR[31:28] == 4'h2));

    assign w_cpu_i_HRDATA = r_i_bootrom_dphase ? w_bootrom_HRDATA   : w_arb_i_HRDATA;
    assign w_cpu_i_HREADY = r_i_bootrom_dphase ? w_bootrom_HREADY   : w_arb_i_HREADY;
    assign w_cpu_d_HRDATA = r_d_bootrom_dphase ? w_d_bootrom_HRDATA :
                            r_d_periph_dphase  ? w_apb_prdata_ahb   :
                            r_d_fb_dphase      ? w_fb_HRDATA        :
                            r_d_ddr2_dphase    ? w_ddr2_HRDATA      : w_arb_d_HRDATA;
    assign w_cpu_d_HREADY = r_d_bootrom_dphase ? w_d_bootrom_HREADY :
                            r_d_periph_dphase  ? w_apb_hready_ahb   :
                            r_d_fb_dphase      ? w_fb_HREADY        :
                            r_d_ddr2_dphase    ? w_ddr2_HREADY      : w_arb_d_HREADY;
    assign w_cpu_rst_n    = w_rst_n & r_cpu_run & ~w_ej_srst;

    // SRAM command-port mux: sram_walking_bist owns the SRAM from reset until it
    // finishes; then the CPU leaves reset and its AHB arbiter owns the SRAM.
    assign w_cpu_sram_mode = r_cpu_run;
    assign w_sram_req      = w_cpu_sram_mode ? w_arb_req     : w_bist_req;
    assign w_sram_wr_en    = w_cpu_sram_mode ? w_arb_wr_en   : w_bist_wr_en;
    assign w_sram_adr      = w_cpu_sram_mode ? w_arb_adr    : w_bist_adr;
    assign w_sram_byte_en  = w_cpu_sram_mode ? w_arb_byte_en : w_bist_byte_en;
    assign w_sram_wdat     = w_cpu_sram_mode ? w_arb_wdata   : w_bist_wdata;

    // LEDs: heartbeat, SRAM-mode indicator, SRAM BIST pass/fail (meaningful
    // only in BIST mode), SysACE gate, debounced-button/switch diagnostic.
    assign o_led[7]   = r_heartbeat_cnt[24];
    assign o_led[6]   = w_cpu_sram_mode;
    assign o_led[5]   = w_pattern_pass & w_walk_pass;
    assign o_led[4]   = w_sysace_dev_detect & ~w_sysace_fail;
    assign o_led[3]   = w_pattern_fail | w_walk_fail | w_sysace_fail;
    assign o_led[2]   = w_sysace_cf_present;
    assign o_led[1:0] = i_sw[1:0] ^ {2{w_btn_clean[0]}};

    // "LED Positions" bank: direct one-to-one debounced-button diagnostic
    // (o_led_pos[n] lit while i_btn[n] is held), independent of the 8-LED bank
    // above so button state can be read without disturbing it.
    assign o_led_pos  = w_btn_clean;

    // DVI: reset released together with the board reset; open-drain I2C bus
    // (same idiom as apb_i2c's io_scl/io_sda tri-stating).
    assign o_dvi_reset_n = w_rst_n;
    assign t_dvi_scl      = w_dvi_scl_oen ? 1'bz : 1'b0;
    assign t_dvi_sda      = w_dvi_sda_oen ? 1'bz : 1'b0;

    wire w_unused = &{1'b0, w_apb_pslverr, i_sw[7:2],
                      i_sram_zbt_clk_fb, w_sram_bist_done,
                      w_sysace_done, w_sysace_ver, w_sysace_rd_pass,
                      i_sysace_mpirq, w_cpu_i_HPROT, w_cpu_d_HPROT,
                      w_cpu_i_HWDATA, i_dvi_gpio1, w_dvi_init_bus_err,
                      w_dvi_v_count, w_dvi_active_video};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Reset synchronizers (CODING_STANDARDS.md §11: the logic that generates the
    // synchronous resets). The system one has no reset of its own: its power-up
    // value (the declaration's initializer) holds the design in reset until the
    // DCM has locked and i_rst_n is high for two cycles. The pixel and DDR2 ones
    // assert asynchronously (async reset: their source is another clock's reset
    // or a PLL lock) and release on their own clock.
    always_ff @(posedge w_clk) begin : RESET_SYNC
        r_rst_n_sync <= {r_rst_n_sync[0], i_rst_n & w_sys_dcm_locked};
    end : RESET_SYNC

    always_ff @(posedge w_clk_pixel or negedge w_rst_n) begin : PIX_RESET_SYNC
        if (!w_rst_n) r_pix_rst_sync <= 2'b00;
        else          r_pix_rst_sync <= {r_pix_rst_sync[0], 1'b1};
    end : PIX_RESET_SYNC

    always_ff @(posedge w_ddr2_clk0 or negedge w_ddr2_rst_n) begin : DDR2_RESET_SYNC
        if (!w_ddr2_rst_n) r_ddr2_rst_sync <= 2'b00;
        else               r_ddr2_rst_sync <= {r_ddr2_rst_sync[0], 1'b1};
    end : DDR2_RESET_SYNC

    always_ff @(posedge w_clk) begin : HEARTBEAT
        if (!w_rst_n) r_heartbeat_cnt <= '0;
        else          r_heartbeat_cnt <= r_heartbeat_cnt + 25'd1;
    end : HEARTBEAT

    always_ff @(posedge w_clk) begin : SYSACE_CLOCK
        if (!w_rst_n) r_sysace_clk_div <= 2'b00;
        else          r_sysace_clk_div <= r_sysace_clk_div + 2'b01;
    end : SYSACE_CLOCK

    // DVI CH7301C init: one-shot start pulse once the pixel-clock DCM locks
    // (matching the chip's own requirement to be configured before it
    // produces any usable output - see ch7301c_init's README). Holds in a
    // wait state indefinitely if the DCM never locks, which is the correct,
    // safe behavior (never issue I2C traffic against a clock that isn't
    // running/stable yet).
    always_ff @(posedge w_clk_pixel) begin : DVI_INIT
        if (!w_pix_rst_n) begin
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
    end : DVI_INIT

    // DVI test-pattern generator: 8 horizontal color bars, banded on
    // w_dvi_h_count's upper bits (a bring-up pattern for Gate 7's stated
    // goal of "a known test pattern with verified clock and data lanes",
    // not an exact-timing color-bar spec). Blanking during non-active video
    // is handled inside ch7301c_video_if (see its README), so this doesn't
    // need to gate on active_video itself.
    always_ff @(posedge w_clk_pixel) begin : TEST_PATTERN
        if (!w_pix_rst_n) begin
            r_dvi_red   <= 6'h00;
            r_dvi_green <= 6'h00;
            r_dvi_blue  <= 6'h00;
        end
        else begin
            if (w_fb_enable)
                {r_dvi_red, r_dvi_green, r_dvi_blue} <= {w_fb_red, w_fb_green, w_fb_blue};
            else case (w_dvi_h_count[8:6])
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
    end : TEST_PATTERN

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Manually unrolled (not a genvar generate-for loop): XST 14.7's Verilog
    // parser rejects the localparam-based genvar lowering sv2v emits for a
    // generate-for with an indexed part-select in the loop body.
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce0
        ( .i_clk ( w_clk ), .i_rst_n ( w_rst_n ), .i_raw ( i_btn[0] ), .o_clean ( w_btn_clean[0] ) );
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce1
        ( .i_clk ( w_clk ), .i_rst_n ( w_rst_n ), .i_raw ( i_btn[1] ), .o_clean ( w_btn_clean[1] ) );
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce2
        ( .i_clk ( w_clk ), .i_rst_n ( w_rst_n ), .i_raw ( i_btn[2] ), .o_clean ( w_btn_clean[2] ) );
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce3
        ( .i_clk ( w_clk ), .i_rst_n ( w_rst_n ), .i_raw ( i_btn[3] ), .o_clean ( w_btn_clean[3] ) );
    debounce #( .DEBOUNCE_TICKS ( 32'd50_000 ), .RST_VALUE ( 1'b0 ) ) u_debounce4
        ( .i_clk ( w_clk ), .i_rst_n ( w_rst_n ), .i_raw ( i_btn[4] ), .o_clean ( w_btn_clean[4] ) );

    mips32_1x1
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .ADDR_BITS           ( 32               ), // Address width of AHB interfaces
        .DATA_BITS           ( 32               ), // Data width of AHB interfaces
        .EJTAG               ( 1'b1             ), // EJTAG debug, its TAP on USER3 (FEAT-086)
        // No FPU: with it the design needs about 30,100 LUTs of the 28,800 (BUG-090),
        // and no firmware here uses CP1.
        .FPU_ENABLE          ( 1'b0             ))
    u_cpu                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk                 ( w_clk            ), // [ 1] CPU clock (matches everything else on this board)
        .rst_n                ( w_cpu_rst_n       ), // [ 1] Active-low reset, released after the SRAM BIST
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
        .d_HSEL              ( w_core_d_HSEL    ), // [ 1] Data HSEL
        .d_HADDR             ( w_core_d_HADDR   ), // [32] Data HADDR
        .d_HWRITE            ( w_core_d_HWRITE  ), // [ 1] Data HWRITE
        .d_HSIZE             ( w_core_d_HSIZE   ), // [ 3] Data HSIZE
        .d_HTRANS            ( w_core_d_HTRANS  ), // [ 2] Data HTRANS
        .d_HPROT             ( w_core_d_HPROT   ), // [ 4] Data HPROT
        .d_HWDATA            ( w_core_d_HWDATA  ), // [32] Data HWDATA
        .d_HRDATA            ( w_core_d_HRDATA  ), // [32] Data HRDATA
        .d_HREADY            ( w_core_d_HREADY  ), // [ 1] Data HREADY
        .d_HRESP             ( 2'b00            ), // [ 2] Data HRESP (no slave reports errors)
        .hw_irq              ( 6'b0             ), // [ 6] No interrupt lines in this top
        .nmi                 ( 1'b0             ), // [ 1] No NMI source (FEAT-051)
        .soft_reset          ( 1'b0             ), // [ 1] No soft-reset source
        .dint                ( 1'b0             ), // [ 1] Debug interrupts come through the TAP (EjtagBrk)
        .eic_ss              ( 4'd0             ), // [ 4] No EIC (EIC_ENABLE = 0)
        .eic_local           (                  ), // [ 4]
        .eic_ack             (                  ),
        .ej_tck              ( w_ej_tck         ), // [ 1] EJTAG TAP, from ml505_ejtag_tunnel (FEAT-086)
        .ej_tms              ( w_ej_tms         ), // [ 1]
        .ej_tdi              ( w_ej_tdi         ), // [ 1]
        .ej_trst_n           ( w_ej_trst_n      ), // [ 1]
        .ej_tdo              ( w_ej_tdo         ), // [ 1]
        .ej_tdo_oe           ( w_ej_tdo_oe      ), // [ 1]
        .ej_prrst            (                  ), // [ 1] Unused: OpenOCD resets through SRST
        .ej_perrst           (                  ));// [ 1]

    // The data bus: the CPU's data port and the PCIe endpoint (one transfer at a
    // time) share it; see ml505_ahb_arb2.
    ml505_ahb_arb2 u_data_arb
    (   .i_clk      ( w_clk           ), .i_rst_n    ( w_rst_n          ),
        .i_c_HSEL   ( w_core_d_HSEL   ), .i_c_HADDR  ( w_core_d_HADDR   ), .i_c_HWRITE ( w_core_d_HWRITE ),
        .i_c_HSIZE  ( w_core_d_HSIZE  ), .i_c_HTRANS ( w_core_d_HTRANS  ), .i_c_HPROT  ( w_core_d_HPROT  ),
        .i_c_HWDATA ( w_core_d_HWDATA ), .o_c_HRDATA ( w_core_d_HRDATA  ), .o_c_HREADY ( w_core_d_HREADY ),
        .i_p_req    ( w_pcie_req      ), .i_p_adr   ( w_pcie_adr      ), .i_p_wr  ( w_pcie_wr    ),
        .i_p_size   ( w_pcie_size     ), .i_p_wdata  ( w_pcie_wdata     ), .o_p_done   ( w_pcie_done     ),
        .o_p_rdata  ( w_pcie_rdata    ),
        .o_HSEL     ( w_cpu_d_HSEL    ), .o_HADDR    ( w_cpu_d_HADDR    ), .o_HWRITE   ( w_cpu_d_HWRITE  ),
        .o_HSIZE    ( w_cpu_d_HSIZE   ), .o_HTRANS   ( w_cpu_d_HTRANS   ), .o_HPROT    ( w_cpu_d_HPROT   ),
        .o_HWDATA   ( w_cpu_d_HWDATA  ), .i_HRDATA   ( w_cpu_d_HRDATA   ), .i_HREADY   ( w_cpu_d_HREADY  ));

    // PCI Express x1 endpoint: BAR0 = peripherals, BAR1 = SRAM, BAR2 = DDR2.
    ml505_pcie u_pcie
    (   .i_refclk_p ( i_pcie_clk_p      ), .i_refclk_n ( i_pcie_clk_n       ),
        .i_rxp      ( i_pcie_rxp        ), .i_rxn      ( i_pcie_rxn         ),
        .o_txp      ( o_pcie_txp        ), .o_txn      ( o_pcie_txn         ),
        .i_clk      ( w_clk           ), .i_rst_n    ( w_rst_n          ), .i_pcie_rst_n ( w_rst_n ),
        .o_req      ( w_pcie_req      ), .o_adr     ( w_pcie_adr      ), .o_wr    ( w_pcie_wr    ),
        .o_size     ( w_pcie_size     ), .o_wdata    ( w_pcie_wdata     ), .i_done     ( w_pcie_done     ),
        .i_rdata    ( w_pcie_rdata    ), .o_status   ( w_pcie_status    ),
        .o_clk_status ( w_pcie_clk_status ));

    // Boot ROM, one copy per CPU port (block RAM: ml505_boot_rom reads on the
    // clock edge, which XST maps onto RAMB36; boot_rom_ahb's register-then-async
    // read came out in LUTs).
    ml505_boot_rom #(.DEPTH_WORDS(4096), .AW(12), .HEX_FILE("sw/boot_rom.hex")) u_boot_rom
    (   .clk ( w_clk ), .HSEL ( w_i_bootrom_sel ), .HTRANS ( w_cpu_i_HTRANS ), .HADDR ( w_cpu_i_HADDR ),
        .HRDATA ( w_bootrom_HRDATA ), .HREADY ( w_bootrom_HREADY ));

    ml505_boot_rom #(.DEPTH_WORDS(4096), .AW(12), .HEX_FILE("sw/boot_rom.hex")) u_boot_rom_d
    (   .clk ( w_clk ), .HSEL ( w_d_bootrom_sel ), .HTRANS ( w_cpu_d_HTRANS ), .HADDR ( w_cpu_d_HADDR ),
        .HRDATA ( w_d_bootrom_HRDATA ), .HREADY ( w_d_bootrom_HREADY ));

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
        .clk                 ( w_clk            ), // [ 1] Clock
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
        .i_clk               ( w_clk            ), // [ 1] Clock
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
        .i_d_HSEL            ( w_cpu_d_HSEL & ~w_d_periph_sel & ~w_d_bootrom_sel & ~w_d_fb_sel & ~w_d_ddr2_sel ), // [ 1] Select (SRAM region only)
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
        .o_addr              ( w_arb_adr       ), // [24] Word address
        .o_byte_en           ( w_arb_byte_en    ), // [ 4] Byte enable
        .o_wdata             ( w_arb_wdata      ), // [32] Write data
        .i_rdata             ( w_sram_rdat      ), // [32] Read data (broadcast from the real controller)
        .i_rdata_valid       ( w_sram_rdat_val  ));// [ 1] Read data valid (broadcast)

    ml505_apb_peripherals
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                   ( 32               ), // Data width
        .CLK_FREQ            ( 25_000_000       )) // Clock frequency (w_clk)
    u_apb_peripherals                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( w_clk            ), // [ 1] Global clock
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
        .o_uart0_txd         ( o_uart1_tx         ), // [ 1] UART0 transmit data
        .i_uart0_rxd         ( i_uart1_rx         ), // [ 1] UART0 receive data
        .o_uart1_txd         ( o_uart2_tx         ), // [ 1] UART1 transmit data
        .i_uart1_rxd         ( i_uart2_rx         ), // [ 1] UART1 receive data
        .t_i2c_scl           ( t_iic_scl          ), // [ 1] I2C clock
        .t_i2c_sda           ( t_iic_sda          ), // [ 1] I2C data
        .o_mailbox           ( w_mailbox        ), // [512] Mailbox words
        .o_mailbox2          ( w_mailbox2       ), // [512] Slot 6 mailbox words
        .o_lcd_db            ( o_lcd_db           ), // [ 4] LCD DB7-DB4
        .o_lcd_rs            ( o_lcd_rs           ), // [ 1] LCD register select
        .o_lcd_rw            ( o_lcd_rw           ), // [ 1] LCD read/write
        .o_lcd_e             ( o_lcd_e            ), // [ 1] LCD enable
        .i_ps2_clk           ( i_ps2_clk          ), // [ 1] PS/2 keyboard clock
        .i_ps2_data          ( i_ps2_data         ));// [ 1] PS/2 keyboard data

    zbt_sram_controller
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AW                  ( 24               ), // Address width
        .DW                  ( 32               ), // Data width
        .WRITE_LATENCY       ( 2                ), // Pipelined ZBT late write
        .READ_LATENCY        ( 4                )) // Up to the n+3 sample, plus the alignment register
    u_sram_controller                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( w_clk            ), // [ 1] Clock input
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
        .o_sram_a            ( w_ctl_word_a     ), // [AW] SRAM word address (remapped onto o_sram_a)
        .o_sram_cen_n        ( w_ctl_cen        ), // [ 1] SRAM chip enable (active low)
        .o_sram_oen_n        ( w_ctl_oen        ), // [ 1] SRAM output enable (active low)
        .o_sram_wen_n        ( w_ctl_wen        ), // [ 1] SRAM write enable (active low)
        .o_sram_ben_n        ( w_ctl_ben        ), // [DW/8] SRAM byte enable (active low)
        .o_sram_adv_ld_n     ( w_ctl_adv        ), // [ 1] SRAM address valid/load (active low)
        .o_sram_dq           ( w_ctl_dq_out     ), // [DW] SRAM data output
        .o_sram_dq_oe        ( w_ctl_dq_oe      ), // [ 1] SRAM data output enable
        .i_sram_dq           ( w_sram_dq_in     ));// [DW] SRAM data, from the selected IDDR sample

    sram_walking_bist
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AW                  ( 18               ), // SRAM word-address width (256K words)
        .DW                  ( 32               ), // SRAM data width (bits)
        .PATTERN_ADDR        ( 18'h0_0000       )) // Initial pattern address for the SRAM BIST
    u_sram_bist                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( w_clk            ), // [ 1] Clock input
        .i_rst_n             ( w_bist_rst_n     ), // [ 1] Active-low reset input
        //-----------------------------------------//------------------------------------
        // SRAM BIST Interface Signals             // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_req               ( w_bist_req       ), // [ 1] Request signal for SRAM BIST
        .o_wr_en             ( w_bist_wr_en     ), // [ 1] Write enable signal for SRAM
        .o_addr              ( w_bist_word_adr ), // [18] Word address for SRAM access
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
        .o_mpa               ( o_sysace_mpa       ), // [ 1] SYSACE memory page address output
        .o_cen_n             ( o_sysace_cen       ), // [ 1] Chip enable signal for SYSACE
        .o_oen_n             ( o_sysace_oen       ), // [ 1] Output enable signal for SYSACE
        .o_wen_n             ( o_sysace_wen       ), // [ 1] Write enable signal for SYSACE
        .o_sysace_clk        ( o_sysace_clk       ), // [ 1] SYSACE clock output
        .o_mpd_out           ( w_sysace_mpd_out ), // [16] Multipurpose data output for SYSACE
        .o_mpd_oe            ( w_sysace_mpd_oe  ), // [ 1] Multipurpose data output enable for SYSACE
        .i_mpd_in            ( t_sysace_mpd       ));// [16] Multipurpose data input for SYSACE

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

    // DVI pixel clock: 100 MHz w_clk -> ~25 MHz (CLKFX_MULTIPLY=2,
    // CLKFX_DIVIDE=8) via DCM_ADV. Not an exact 25.175 MHz (640x480's
    // nominal rate) - DCM_ADV's CLKFX ratio is an integer M/D pair and
    // 25.175 MHz has no small-integer ratio to 100 MHz; ~0.7% off is within
    // what DVI monitors commonly tolerate for a Gate 7 bring-up pattern.
    // w_clk feeds CLKIN directly (no separate IBUFG instantiated here) -
    // ml505.xst's "Add IO Buffers: YES" already inserts the input buffer on
    // the top-level w_clk port, which is what every other use of w_clk in
    // this design already relies on (confirmed meeting timing via `make
    // bit`); adding a second, explicit IBUFG here would double-buffer it.
    DCM_ADV
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLKDV_DIVIDE        ( 4.0              ), // 100 MHz / 4 = 25 MHz pixel clock (CLKFX's minimum is 32 MHz)
        .CLKIN_PERIOD        ( 10.0             )) // 100 MHz input period, ns
    u_dvi_dcm                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks                                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .CLKIN               ( i_clk_100        ), // [ 1] 100 MHz board clock
        .CLKFB               ( w_dcm_clkfb      ), // [ 1] Feedback (BUFG'd CLK0)
        .CLK0                ( w_dcm_clk0       ), // [ 1] 100 MHz output (feeds CLKFB via BUFG)
        .CLKFX                (                  ),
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
        .CLKDV               ( w_dcm_clkfx      ), // [ 1] 25 MHz pixel clock (feeds clk_pixel via BUFG)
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

    // System clock DCM: 100 MHz / 4 on CLKDV (25 MHz).
    DCM_ADV #(.CLKDV_DIVIDE(4.0), .CLKIN_PERIOD(10.0)) u_sys_dcm
    (   .CLKIN ( i_clk_100 ), .CLKFB ( w_sys_dcm_clkfb ), .RST ( ~i_rst_n ),
        .CLK0 ( w_sys_dcm_clk0 ), .CLKDV ( w_dcm_clkdv ), .LOCKED ( w_sys_dcm_locked ),
        .CLK90 ( ), .CLK180 ( ), .CLK270 ( ), .CLK2X ( ), .CLK2X180 ( ), .CLKFX ( ), .CLKFX180 ( ),
        .DO ( ), .DRDY ( ), .PSDONE ( ),
        .DADDR ( 7'b0 ), .DCLK ( 1'b0 ), .DEN ( 1'b0 ), .DI ( 16'b0 ), .DWE ( 1'b0 ),
        .PSCLK ( 1'b0 ), .PSEN ( 1'b0 ), .PSINCDEC ( 1'b0 ));
    BUFG u_sys_clkfb_bufg (.I(w_sys_dcm_clk0), .O(w_sys_dcm_clkfb));
    BUFG u_sys_clk_bufg   (.I(w_dcm_clkdv),    .O(w_clk));

    // DDR2 clocks: PLL on the system DCM's 100 MHz CLK0, VCO 600 MHz.
    // CLKOUT0 150 MHz, CLKOUT1 150 MHz at 270 degrees, CLKOUT2 200 MHz.
    PLL_BASE #(.BANDWIDTH("OPTIMIZED"), .CLKIN_PERIOD(10.0), .DIVCLK_DIVIDE(1),
               .CLKFBOUT_MULT(6), .CLKFBOUT_PHASE(0.0),
               .CLKOUT0_DIVIDE(4), .CLKOUT0_PHASE(0.0),   .CLKOUT0_DUTY_CYCLE(0.5),
               .CLKOUT1_DIVIDE(4), .CLKOUT1_PHASE(270.0), .CLKOUT1_DUTY_CYCLE(0.5),
               .CLKOUT2_DIVIDE(3), .CLKOUT2_PHASE(0.0),   .CLKOUT2_DUTY_CYCLE(0.5),
               .COMPENSATION("SYSTEM_SYNCHRONOUS")) u_ddr2_pll
    (   .CLKIN ( w_sys_dcm_clkfb ), .CLKFBIN ( w_ddr2_pll_fb ), .RST ( ~w_sys_dcm_locked ),
        .CLKFBOUT ( w_ddr2_pll_fb ), .CLKOUT0 ( w_ddr2_pll_clk0 ), .CLKOUT1 ( w_ddr2_pll_clk270 ),
        .CLKOUT2 ( w_ddr2_pll_clk200 ), .CLKOUT3 ( ), .CLKOUT4 ( ), .CLKOUT5 ( ),
        .LOCKED ( w_ddr2_pll_locked ));
    BUFG u_ddr2_clk0_bufg   (.I(w_ddr2_pll_clk0),   .O(w_ddr2_clk0));
    BUFG u_ddr2_clk270_bufg (.I(w_ddr2_pll_clk270), .O(w_ddr2_clk270));
    BUFG u_ddr2_clk200_bufg (.I(w_ddr2_pll_clk200), .O(w_ddr2_clk200));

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
        .dvi_clk_p           ( o_dvi_clk_p        ), // [ 1] Differential pixel clock+
        .dvi_clk_n           ( o_dvi_clk_n        ), // [ 1] Differential pixel clock-
        .dvi_data            ( o_dvi_data         ), // [12] DDR video data bus
        .dvi_hsync           ( o_dvi_hsync        ), // [ 1] HSync to the chip
        .dvi_vsync           ( o_dvi_vsync        ), // [ 1] VSync to the chip
        .dvi_de              ( o_dvi_de           ), // [ 1] DataEnable to the chip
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
        .dvi_scl_in          ( t_dvi_scl          ), // [ 1] SCL bus value
        .dvi_sda_oen         ( w_dvi_sda_oen    ), // [ 1] SDA drive
        .dvi_sda_in          ( t_dvi_sda          ));// [ 1] SDA bus value

    //-----------------------------------------------------------------------------------
    // SRAM latency probe and JTAG debug register
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_clk) begin : BUS_TRACKING
        if (!w_rst_n) begin
            r_cpu_run          <= 1'b0;
            r_i_bootrom_dphase <= 1'b0;
            r_d_bootrom_dphase <= 1'b0;
            r_d_periph_dphase  <= 1'b0;
            r_d_fb_dphase      <= 1'b0;
            r_d_ddr2_dphase    <= 1'b0;
            r_dbg_i_adr        <= 32'd0;
            r_dbg_d_adr        <= 32'd0;
            r_dbg_d_wr         <= 1'b0;
            r_dbg_d_count      <= 16'd0;
            r_dbg_vec_count    <= 8'd0;
        end
        else begin
            if (w_dbg_cmd)
                r_cpu_run <= 1'b0;          // JTAG rerun: probe, BIST, then the CPU again
            else if (w_sram_bist_done)
                r_cpu_run <= 1'b1;
            if (w_cpu_i_HSEL && w_cpu_i_HTRANS[1] && w_cpu_i_HREADY) begin
                r_i_bootrom_dphase <= w_i_bootrom_sel;
                r_dbg_i_adr        <= w_cpu_i_HADDR;
                if (w_cpu_i_HADDR == 32'h1FC0_0000 && r_dbg_vec_count != 8'hFF)
                    r_dbg_vec_count <= r_dbg_vec_count + 8'd1;
            end
            if (w_cpu_d_HSEL && w_cpu_d_HTRANS[1] && w_cpu_d_HREADY) begin
                r_dbg_d_adr        <= w_cpu_d_HADDR;
                r_dbg_d_wr         <= w_cpu_d_HWRITE;
                r_dbg_d_count      <= r_dbg_d_count + 16'd1;
                r_d_bootrom_dphase <= w_d_bootrom_sel;
                r_d_periph_dphase  <= w_d_periph_sel;
                r_d_fb_dphase      <= w_d_fb_sel;
                r_d_ddr2_dphase    <= w_d_ddr2_sel;
            end
            else if (w_cpu_d_HREADY) begin
                r_d_bootrom_dphase <= 1'b0;
                r_d_periph_dphase  <= 1'b0;
                r_d_fb_dphase      <= 1'b0;
                r_d_ddr2_dphase    <= 1'b0;
            end
        end
    end : BUS_TRACKING

    always_ff @(posedge w_clk) begin : BIST_RUN
        if (!w_rst_n)
            r_bist_run <= 1'b0;
        else
            r_bist_run <= w_probe_done & ~w_dbg_cmd;
    end : BIST_RUN

    ml505_ahb_framebuffer u_framebuffer
    (   .i_clk     ( w_clk          ),
        .i_rst_n   ( w_rst_n        ),
        .i_HSEL      ( w_d_fb_sel     ),
        .i_HWRITE    ( w_cpu_d_HWRITE ),
        .i_HTRANS    ( w_cpu_d_HTRANS ),
        .i_HSIZE     ( w_cpu_d_HSIZE  ),
        .i_HADDR     ( w_cpu_d_HADDR  ),
        .i_HWDATA    ( w_cpu_d_HWDATA ),
        .o_HRDATA    ( w_fb_HRDATA    ),
        .o_HREADY    ( w_fb_HREADY    ),
        .i_clk_pixel ( w_clk_pixel    ),
        .i_h_count   ( w_dvi_h_count  ),
        .i_v_count   ( w_dvi_v_count  ),
        .o_red     ( w_fb_red       ),
        .o_green   ( w_fb_green     ),
        .o_blue    ( w_fb_blue      ),
        .o_enable  ( w_fb_enable    ));

    ml505_sram_probe u_sram_probe
    (   .i_clk         ( w_clk           ),
        .i_rst_n       ( w_rst_n         ),
        .i_start       ( w_dbg_cmd       ),
        .o_active      ( w_probe_active  ),
        .o_done        ( w_probe_done    ),
        .o_samples     ( w_probe_samples ),
        .o_sram_clk    ( w_probe_clk     ),
        .o_sram_word_a ( w_probe_word_a  ),
        .o_sram_cs_n   ( w_probe_cen     ),
        .o_sram_oe_n   ( w_probe_oen     ),
        .o_sram_we_n   ( w_probe_wen     ),
        .o_sram_ben_n  ( w_probe_ben     ),
        .o_sram_dq     ( w_probe_dq_out  ),
        .o_sram_dq_oe  ( w_probe_dq_oe   ),
        .i_sram_dq     ( w_dq_rise       ));

    ml505_jtag_debug #(.W(1760), .CFG_RESET(8'h05)) u_jtag_debug
    (   .i_clk    ( w_clk        ),
        .i_rst_n  ( w_rst_n      ),
        .i_status ( w_dbg_status ),
        .o_cmd    ( w_dbg_cmd    ),
        .o_cfg    ( w_sram_cfg   ),
        .o_op     (              ),
        .o_op_data(              ));

    // The CPU's EJTAG TAP on USER3 (IR 0x3E2), for OpenOCD through host/ejtag_bridge.py
    // (FEAT-086). TCK is 25 MHz / 48, about 520 kHz, slow enough for the core's
    // processor-access handshake to keep up with OpenOCD's queued scans. The RTL keeps
    // up at 25 MHz / 24; Yosys's netlist of the core, simulated, needs 48 (BUG-090).
    ml505_ejtag_tunnel #(.N(116), .HALF(24), .CHAIN(3)) u_ejtag_tunnel
    (   .i_clk    ( w_clk          ),
        .i_rst_n  ( w_rst_n        ),
        .o_tck    ( w_ej_tck_raw   ),
        .o_tms    ( w_ej_tms       ),
        .o_tdi    ( w_ej_tdi       ),
        .o_trst_n ( w_ej_trst_n    ),
        .o_srst   ( w_ej_srst      ),
        .i_tdo    ( w_ej_tdo       ),
        .i_tdo_oe ( w_ej_tdo_oe    ));

    BUFG u_ej_tck_bufg ( .I ( w_ej_tck_raw ), .O ( w_ej_tck ) );

    // DDR2 controller, with its calibration JTAG register on USER2 (IR 0x3C3), in
    // clk0. The register's configuration starts with IODELAY tap 5 on every lane,
    // the middle of the read window measured on the board at 150 MHz (2026-11-26).
    ml505_jtag_debug #(.W(1536), .CHAIN(2), .CW(64), .OW(64), .CFG_RESET(64'h0000145145145145)) u_ddr2_jtag
    (   .i_clk    ( w_ddr2_clk0     ),
        .i_rst_n  ( w_ddr2_rst0_n   ),
        .i_status ( w_ddr2_status   ),
        .o_cmd    ( w_ddr2_run      ),
        .o_cfg    ( w_ddr2_cfg      ),
        .o_op     ( w_ddr2_jop      ),
        .o_op_data( w_ddr2_jop_data ));

    ml505_ahb_ddr2 u_ddr2_bridge
    (   .i_clk      ( w_clk            ),
        .i_rst_n    ( w_rst_n          ),
        .i_HSEL       ( w_d_ddr2_sel     ),
        .i_HWRITE     ( w_cpu_d_HWRITE   ),
        .i_HTRANS     ( w_cpu_d_HTRANS   ),
        .i_HSIZE      ( w_cpu_d_HSIZE    ),
        .i_HADDR      ( {w_cpu_d_HADDR[29] & w_cpu_d_HADDR[27], w_cpu_d_HADDR[26:0]} ),
        .i_HWDATA     ( w_cpu_d_HWDATA   ),
        .i_HREADY     ( w_cpu_d_HREADY   ),
        .o_HRDATA     ( w_ddr2_HRDATA    ),
        .o_HREADYOUT  ( w_ddr2_HREADY    ),
        .i_clk0       ( w_ddr2_clk0      ),
        .i_rst0_n   ( w_ddr2_rst_n     ),
        .o_req      ( w_ddr2_req       ),
        .o_wr    ( w_ddr2_req_wr ),
        .o_adr     ( w_ddr2_req_adr  ),
        .o_wdata    ( w_ddr2_req_wdata ),
        .o_be       ( w_ddr2_req_be    ),
        .i_ack      ( w_ddr2_ack       ),
        .i_rdata    ( w_ddr2_rdata     ));

    ml505_ddr2_controller u_ddr2_ctrl
    (   .i_bus_req   ( w_ddr2_req       ),
        .i_bus_wr ( w_ddr2_req_wr ),
        .i_bus_adr  ( w_ddr2_req_adr  ),
        .i_bus_wdata ( w_ddr2_req_wdata ),
        .i_bus_be    ( w_ddr2_req_be    ),
        .o_bus_ack   ( w_ddr2_ack       ),
        .o_bus_rdata ( w_ddr2_rdata     ),
        .i_jop       ( w_ddr2_jop       ),
        .i_jop_data  ( w_ddr2_jop_data  ),
        .i_clk0       ( w_ddr2_clk0    ),
        .i_clk270     ( w_ddr2_clk270  ),
        .i_clk_ref    ( w_ddr2_clk200  ),
        .i_rst_n    ( w_ddr2_rst_n   ),
        .i_run      ( w_ddr2_run     ),
        .i_cfg      ( w_ddr2_cfg     ),
        .o_status   ( w_ddr2_status  ),
        .o_ddr2_a     ( o_ddr2_a         ),
        .o_ddr2_ba    ( o_ddr2_ba        ),
        .o_ddr2_ras_n ( o_ddr2_ras_n     ),
        .o_ddr2_cas_n ( o_ddr2_cas_n     ),
        .o_ddr2_we_n  ( o_ddr2_we_n      ),
        .o_ddr2_cs_n  ( o_ddr2_cs_n      ),
        .o_ddr2_cke   ( o_ddr2_cke       ),
        .o_ddr2_odt   ( o_ddr2_odt       ),
        .o_ddr2_clk   ( o_ddr2_clk       ),
        .o_ddr2_clk_n ( o_ddr2_clk_n     ),
        .o_ddr2_dm    ( o_ddr2_dm        ),
        .t_ddr2_dq    ( t_ddr2_dq        ),
        .t_ddr2_dqs   ( t_ddr2_dqs       ),
        .t_ddr2_dqs_n ( t_ddr2_dqs_n     ));

endmodule : fpga_top
`default_nettype wire
