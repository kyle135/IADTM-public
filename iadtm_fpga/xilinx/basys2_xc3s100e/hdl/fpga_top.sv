// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Top-level FPGA module for the Basys2 board with XC3S250E FPGA
// 
//---------------------------------------------------------------------------------------
`default_nettype none
module fpga_top
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       i_clk,                // 50 MHz clock input (matches basys2.ucf net i_clk)
    //--------------------------------------//-------------------------------------------
    // PS/2 interface pins                  // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       ps2_clk,              // PS/2 clock (board pulls up; FPGA samples only)
    input  wire       ps2_dat,              // PS/2 data
    //--------------------------------------//-------------------------------------------
    // Buttons                              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [3:0] btn,                  // Buttons
    //--------------------------------------//-------------------------------------------
    // PMOD A/B/C/D (1x6) interface pins    // Descriptions
    //--------------------------------------//-------------------------------------------
    inout  wire [3:0] ja,                   // PMOD A
    inout  wire [3:0] jb,                   // PMOD B
    inout  wire [3:0] jc,                   // PMOD C
    inout  wire [3:0] jd,                   // PMOD D
    //--------------------------------------//-------------------------------------------
    // 7-Segment display (x4)               // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [3:0] o_seg_an,             // 7-segment display anodes (select)
    output wire       o_seg_ca,             // 7-segment display A Leg
    output wire       o_seg_cb,             // 7-segment display B Leg
    output wire       o_seg_cc,             // 7-segment display C Leg
    output wire       o_seg_cd,             // 7-segment display D Leg
    output wire       o_seg_ce,             // 7-segment display E Leg
    output wire       o_seg_cf,             // 7-segment display F Leg
    output wire       o_seg_cg,             // 7-segment display G Leg
    output wire       o_seg_dp,             // 7-segment display decimal point
    //--------------------------------------//-------------------------------------------
    // Switches                             // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [7:0] sw,                   // Switches   
    //--------------------------------------//-------------------------------------------
    // LEDs                                 // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [7:0] led,                  // LEDs   
    //--------------------------------------//-------------------------------------------
    // VGA interface pins                   // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [2:0] vga_r,                // VGA red
    output wire [2:0] vga_g,                // VGA green
    output wire [1:0] vga_b,                // VGA blue
    output wire       vga_hsync,            // VGA horizontal sync
    output wire       vga_vsync             // VGA vertical sync
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    reg        r_cpu_clk_div = 1'b0;
    wire       w_rst_btn_n = ~btn[3];   // Raw reset button (btn[3], board convention), asynchronous
    reg  [1:0] r_rst_sync = 2'b00;      // Reset synchronizer: assert at once, release on i_clk
    wire       w_rst_n = r_rst_sync[1]; // Active-low reset, released synchronously to i_clk
    // 7-Segement display signals       //-----------------------------------------------
    wire [3:0] w_seg_dig;               // Digit-select, one-hot active-low
    wire [7:0] w_seg_seg;               // Segment cathodes: [7]=dp [6:0]=gfedcba
    // VGA signals                      //-----------------------------------------------
    wire [9:0] w_vga_r;                 // apb_vga red channel (10-bit)
    wire [9:0] w_vga_g;                 // apb_vga green channel (10-bit)
    wire [9:0] w_vga_b;                 // apb_vga blue channel (10-bit)
    // Shared APB bus fanned            //-----------------------------------------------
    wire [15:0] w_apb_paddr;            // APB address bus
    wire [ 2:0] w_apb_pprot;            // APB protection signals
    wire        w_apb_penable;          // APB enable
    wire        w_apb_pwrite;           // APB write
    wire [31:0] w_apb_pwdata;           // APB write data
    wire [31:0] w_apb_prdata;           // APB read data
    wire [ 3:0] w_apb_pstrb;            // APB write strobe
    // 7-Segment Display APB interface  //-----------------------------------------------
    wire        w_apb_seg_psel;         // APB select for 7-segment display peripheral
    wire [31:0] w_apb_seg_prdata;       // APB read data for 7-segment display peripheral
    wire        w_apb_seg_pready;       // APB ready signal for 7-segment display peripheral
    wire        w_apb_seg_pslverr;      // APB slave error signal for 7-segment display peripheral
    // PS2 Keyboard APB interface       //-----------------------------------------------
    wire        w_apb_ps2_psel;         // APB select for PS2 keyboard peripheral
    wire [31:0] w_apb_ps2_prdata;       // APB read data for PS2 keyboard peripheral
    wire        w_apb_ps2_pready;       // APB ready signal for PS2 keyboard peripheral
    wire        w_apb_ps2_pslverr;      // APB slave error signal for PS2 keyboard peripheral
    wire        w_apb_vga_psel;         // APB select for VGA peripheral
    wire [31:0] w_apb_vga_prdata;       // APB read data for VGA peripheral
    wire        w_apb_vga_pready;       // APB ready signal for VGA peripheral
    wire        w_apb_vga_pslverr;      // APB slave error signal for VGA peripheral
    wire [31:0] w_apb_prdata;           // muxed read data back to the 6502 (byte 0 used)

    wire [15:0] w_cpu_adr;
    wire [ 7:0] w_cpu_dat_o;         // CPU write data
    reg  [ 7:0] w_cpu_dat_i;         // CPU read data (muxed below)
    wire        w_cpu_rd_wr_n;       // 1=read, 0=write
    wire        w_cpu_clk;           // CPU clock derived from the divided clock signal
    wire [7:0]  w_ram_rdata;         // Read data from RAM based on the lower 11 address bits

    wire        w_sel_ram    = (w_cpu_adr[15:11] == 5'b0_0000);       // $0000-$07FF
    wire        w_sel_rom    = (w_cpu_adr[15:8]  == 8'hFF);           // $FF00-$FFFF
    wire        w_sel_periph = (w_cpu_adr[15:10] == 6'b00_1000);      // $2000-$23FF

    reg  [7:0] r_ram [0:2047];        // 2 KB RAM (zero page, stack, variables)
    wire [7:0] w_rom_bram_data;       // Synchronous BRAM read data
    wire       w_rom_bram_parity;     // Unused BRAM parity output
    reg  [7:0] r_rom_cache [0:31];    // Fast CPU-side instruction cache
    wire [7:0] r_rom_byte;            // CPU-side ROM read data
    reg  [10:0] r_rom_copy_addr;      // Includes one-cycle BRAM read pipeline
    reg        r_rom_ready;           // Releases the CPU after cache fill
    wire       w_cpu_rst_n;
    integer    i;                     // RAM zero-init loop index

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_cpu_clk = r_cpu_clk_div;               // CPU clock derived from the divided clock signal
    assign w_cpu_rst_n = w_rst_n & r_rom_ready;     // CPU reset is active low and depends on the ROM being ready.
    // mos_6502 + RAM/ROM/APB memory map (16-bit address space):
    //   $0000-$07FF RAM (2 KB)
    assign r_rom_byte = ((w_cpu_adr[7:0] == 8'hFA) ||
                         (w_cpu_adr[7:0] == 8'hFC) ||
                         (w_cpu_adr[7:0] == 8'hFE)) ? 8'h00 :
                        ((w_cpu_adr[7:0] == 8'hFB) ||
                         (w_cpu_adr[7:0] == 8'hFD) ||
                         (w_cpu_adr[7:0] == 8'hFF)) ? 8'hFF :
                        r_rom_cache[w_cpu_adr[4:0]];
    // u_mos_6502 drives the APB peripherals below through u_apb_io_decoder.
    // LEDs and PMODs expose the live board/CPU diagnostic state.
    assign led = sw ^ {5'b00000, btn[2:0]};
    assign ja = w_cpu_adr[3:0];
    assign jb = w_cpu_adr[7:4];
    assign jc = {w_cpu_rd_wr_n, w_cpu_adr[10:8]};
    assign jd = {w_cpu_clk, w_cpu_adr[14:12]};
    // Unpack the generic dig/seg bus onto the board's per-pin anode/cathode nets.
    assign o_seg_an              = w_seg_dig;
    assign {o_seg_dp,
            o_seg_cg, o_seg_cf, o_seg_ce, o_seg_cd,
            o_seg_cc, o_seg_cb, o_seg_ca} = w_seg_seg;


    // Read data mux: ROM, RAM, APB peripherals, or open bus. The RAM array read is
    // pulled out into its own continuous assign so no memory-array indexing appears
    // inside a combinational always block (XST's implicit-sensitivity-list parser
    // rejects that combination).
    assign w_ram_rdata = r_ram[w_cpu_adr[10:0]];

    always @(*) begin : CPU_READ_MUX
        if (w_sel_rom)         w_cpu_dat_i = r_rom_byte;
        else if (w_sel_ram)    w_cpu_dat_i = w_ram_rdata;
        else if (w_sel_periph) w_cpu_dat_i = w_apb_prdata[7:0];
        else                   w_cpu_dat_i = 8'h00;
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    initial for (i = 0; i < 2048; i = i + 1) r_ram[i] = 8'h00; // RAM initialization

    // mos_6502's internal control-unit -> register-file path doesn't close timing
    // at 50 MHz (measured ~47 ns); halve it, same as the SMS/TG16/NES targets do
    // for their own 8-bit CPUs.
    // The button asserts reset at once but releases it two i_clk edges later, so no
    // flop sees reset deassert near its clock edge (the CPU clock below is derived
    // from i_clk, so its first edge follows the release by a full i_clk period).
    always @(posedge i_clk or negedge w_rst_btn_n) begin
        if (!w_rst_btn_n) r_rst_sync <= 2'b00;
        else              r_rst_sync <= {r_rst_sync[0], 1'b1};
    end

    always @(posedge i_clk or negedge w_rst_n) begin
        if (!w_rst_n) r_cpu_clk_div <= 1'b0;
        else          r_cpu_clk_div <= ~r_cpu_clk_div;
    end

    always @(posedge w_cpu_clk or negedge w_rst_n) begin
        if (!w_rst_n) begin
            r_rom_copy_addr <= 11'd0;
            r_rom_ready     <= 1'b0;
        end
        else if (!r_rom_ready) begin
            if (r_rom_copy_addr != 11'd28)
                r_rom_copy_addr <= r_rom_copy_addr + 11'd1;
            else
                r_rom_ready <= 1'b1;
        end
    end

    always @(posedge w_cpu_clk or negedge w_rst_n) begin
        if (!w_rst_n) begin
            r_rom_cache[0] <= 8'h00;
        end
        else if (!r_rom_ready && (r_rom_copy_addr != 11'd0)) begin
            r_rom_cache[r_rom_copy_addr[4:0] - 5'd1] <= w_rom_bram_data;
        end
    end

    always @(posedge w_cpu_clk) begin
        if (w_sel_ram && !w_cpu_rd_wr_n)
            r_ram[w_cpu_adr[10:0]] <= w_cpu_dat_o;
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    RAMB16_S9_S9
    #(  //--------------------------------------------------
        // Parameters
        //---------------------------------------------------
        .WRITE_MODE_A ( "READ_FIRST" ),
        .WRITE_MODE_B ( "READ_FIRST" ),
        .INIT_00      ( 256'h00000000ff034cfdd0caffa2220c8d00a522088d02a920008d00a500e69affa2 ),
        .INIT_01      ( 256'h0000000000000000000000000000000000000000000000000000000000000000 ),
        .INIT_02      ( 256'h0000000000000000000000000000000000000000000000000000000000000000 ),
        .INIT_03      ( 256'h0000000000000000000000000000000000000000000000000000000000000000 ),
        .INIT_04      ( 256'h0000000000000000000000000000000000000000000000000000000000000000 ),
        .INIT_05      ( 256'h0000000000000000000000000000000000000000000000000000000000000000 ),
        .INIT_06      ( 256'h0000000000000000000000000000000000000000000000000000000000000000 ),
        .INIT_07      ( 256'hff00ff00ff000000000000000000000000000000000000000000000000000000 ))
    u_boot_rom
    (   //-----------------------------------//------------------------------------------
        // Port A                            // Size & Descriptions
        //-----------------------------------//------------------------------------------
        .CLKA         ( w_cpu_clk         ), // [ 1] Clock
        .ENA          ( 1'b1              ), // [ 1] Enable
        .SSRA         ( 1'b0              ), // [ 1] Synchronous Set/Reset
        .WEA          ( 1'b0              ), // [ 1] Write Enable
        .ADDRA        ( r_rom_copy_addr   ), // [11] Address
        .DIA          ( 8'h00             ), // [ 8] Data In
        .DIPA         ( 1'b0              ), // [ 1] Parity In
        .DOA          ( w_rom_bram_data   ), // [ 8] Data Out
        .DOPA         ( w_rom_bram_parity ), // [ 1] Parity Out
        //-----------------------------------//------------------------------------------
        // Port B                            // Size & Descriptions
        //-----------------------------------//------------------------------------------
        .CLKB         ( w_cpu_clk         ), // [ 1] Clock
        .ENB          ( 1'b0              ), // [ 1] Enable
        .SSRB         ( 1'b0              ), // [ 1] Synchronous Set/Reset
        .WEB          ( 1'b0              ), // [ 1] Write Enable
        .ADDRB        ( 11'h000           ), // [11] Address
        .DIB          ( 8'h00             ), // [ 8] Data In
        .DIPB         ( 1'b0              ), // [ 1] Parity In
        .DOB          (                   ), // [ 8] Data Out
        .DOPB         (                   ));// [ 1] Parity Out

    mos_6502
    #(  //-------------------------------------//------------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//------------------------------------------
        .A              ( 16                ), // Address bus width in bits
        .D              ( 8                 )) // Data bus width in bits
    u_mos_6502                                 //------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // Clocks and resets                   // Descriptions
        //-------------------------------------//------------------------------------------
        .i_clk          ( w_cpu_clk         ), // [ 1] System clock (phi2)
        .i_rst_n        ( w_cpu_rst_n       ), // [ 1] Active-low asynchronous reset
        .i_phi1         ( 1'b0              ), // [ 1] Phase one clock (unused in baseline)
        .i_m2_ext       ( 1'b1              ), // [ 1] External M2 phase gate (tie high)
        //-------------------------------------//------------------------------------------
        // External interrupts                 // Descriptions
        //-------------------------------------//------------------------------------------
        .i_irq_n        ( 1'b1              ), // [ 1] Active-low IRQ input (unused, tie high)
        .i_nmi_n        ( 1'b1              ), // [ 1] Active-low NMI input (unused, tie high)
        //-------------------------------------//------------------------------------------
        // Bus protocol signals                // Descriptions
        //-------------------------------------//------------------------------------------
        .i_ready_n      ( 1'b1              ), // [ 1] Active-low wait-state request (none needed)
        .i_so_n         ( 1'b1              ), // [ 1] Active-low SO input (unused, tie high)
        //-------------------------------------//------------------------------------------
        // External data bus                   // Descriptions
        //-------------------------------------//------------------------------------------
        .i_dat          ( w_cpu_dat_i       ), // [ 8] Read data bus
        .o_dat          ( w_cpu_dat_o       ), // [ 8] Write data bus
        .o_adr          ( w_cpu_adr         ), // [16] Address bus
        .o_rd_wr_n      ( w_cpu_rd_wr_n     ), // [ 1] Read/write pin (active-low write)
        .o_sync         (                   ), // [ 1] Sync signal (opcode fetch)
        .o_phi2_stopped (                   ));// [ 1] Clock stopped (wait-state)

    // The three peripherals below are all purely combinational (PREADY is always
    // asserted), so this bridge doesn't need a real multi-cycle APB SETUP/ACCESS
    // sequence; PSEL and PENABLE can both just track "a peripheral access is
    // happening this cycle".
    apb_io_decoder
    #(  //-------------------------------------//------------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//------------------------------------------
        .A              ( 16                ), // Shared APB address bus width (bits)
        .D              ( 32                )) // Shared APB data bus width (bits)
    u_apb_io_decoder                           //------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // Master-facing APB port              // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .i_psel         ( w_sel_periph      ), // [ 1] Master select
        .i_penable      ( w_sel_periph      ), // [ 1] APB enable
        .i_pwrite       ( ~w_cpu_rd_wr_n    ), // [ 1] APB direction (1=write)
        .i_paddr        ( w_cpu_adr         ), // [16] APB address bus
        .i_pprot        ( '0                ), // [ 3] APB protection type (ignored)
        .i_pwdata       ( {24'h00, w_cpu_dat_o} ), // [32] APB write data bus
        .i_pstrb        ( 4'b0001           ), // [ 4] APB write strobes (byte 0 only, 8-bit CPU)
        .o_pready       (                   ), // [ 1] APB ready (peripherals never stall)
        .o_prdata       ( w_apb_prdata      ), // [32] APB read data
        .o_pslverr      (                   ), // [ 1] APB slave error (not wired to a CPU trap)
        //-------------------------------------//------------------------------------------
        // Forwarded address/control           // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .o_paddr        ( w_apb_paddr       ), // [16] Forwarded APB address bus
        .o_pprot        ( w_apb_pprot       ), // [ 3] Forwarded APB protection type
        .o_penable      ( w_apb_penable     ), // [ 1] Forwarded APB enable
        .o_pwrite       ( w_apb_pwrite      ), // [ 1] Forwarded APB direction
        .o_pwdata       ( w_apb_pwdata      ), // [32] Forwarded APB write data bus
        .o_pstrb        ( w_apb_pstrb       ), // [ 4] Forwarded APB write strobes
        //-------------------------------------//------------------------------------------
        // Slave 0: seven_segment              // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .s0_psel        ( w_apb_seg_psel    ), // [ 1] Slave select
        .s0_prdata      ( w_apb_seg_prdata  ), // [32] Slave read data
        .s0_pready      ( w_apb_seg_pready  ), // [ 1] Slave ready
        .s0_pslverr     ( w_apb_seg_pslverr ), // [ 1] Slave error
        //-------------------------------------//------------------------------------------
        // Slave 1: ps2_controller             // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .s1_psel        ( w_apb_ps2_psel    ), // [ 1] Slave select
        .s1_prdata      ( w_apb_ps2_prdata  ), // [32] Slave read data
        .s1_pready      ( w_apb_ps2_pready  ), // [ 1] Slave ready
        .s1_pslverr     ( w_apb_ps2_pslverr ), // [ 1] Slave error
        //-------------------------------------//------------------------------------------
        // Slave 2: vga                        // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .s2_psel        ( w_apb_vga_psel    ), // [ 1] Slave select
        .s2_prdata      ( w_apb_vga_prdata  ), // [32] Slave read data
        .s2_pready      ( w_apb_vga_pready  ), // [ 1] Slave ready
        .s2_pslverr     ( w_apb_vga_pslverr ));// [ 1] Slave error

    apb_seven_segment
    #(  //-------------------------------------//------------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//------------------------------------------
        .D              ( 32                ), // APB data width in bits
        .A              ( 16                ), // APB address width in bits
        .O              ( 1                 ), // APB slave-select bus width
        .I              ( 0                 ), // Slave index in i_pselx
        .CLK_HZ         ( 50_000_000        ), // Input clock frequency in Hz
        .REFRESH_HZ     ( 200               )) // Per-digit refresh rate
    u_apb_seven_segment                        //------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // Clocks and resets                   // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .i_pclk         ( i_clk             ), // [ 1] APB clock
        .i_presetn      ( w_rst_n           ), // [ 1] Active-low asynchronous reset
        //-------------------------------------//------------------------------------------
        // APB interface                       // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .i_paddr        ( w_apb_paddr       ), // [24] APB address
        .i_pprot        ( w_apb_pprot       ), // [ 3] APB protection bits (unused)
        .i_pselx        ( w_apb_seg_psel    ), // [ 1] APB select bus
        .i_penable      ( w_apb_penable     ), // [ 1] APB enable (access phase)
        .i_pwrite       ( w_apb_pwrite      ), // [ 1] APB direction (1=write)
        .i_pwdata       ( w_apb_pwdata      ), // [32] APB write data
        .i_pstrb        ( w_apb_pstrb       ), // [ 4] APB write strobes (unused)
        .o_pready       ( w_apb_seg_pready  ), // [ 1] APB ready
        .o_prdata       ( w_apb_seg_prdata  ), // [32] APB read data
        .o_pslverr      ( w_apb_seg_pslverr ), // [ 1] APB slave error
        //-------------------------------------//------------------------------------------
        // 7-segment pads (active-low)         // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .o_dig          ( w_seg_dig         ), // [ 4] Digit-select, one-hot active-low
        .o_seg          ( w_seg_seg         ));// [ 8] Segment cathodes: [7]=dp [6:0]=gfedcba

    apb_ps2_controller
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .D              ( 32                ), // APB data width in bits
        .A              ( 16                ), // APB address width in bits
        .O              ( 1                 ), // APB slave-select bus width
        .I              ( 0                 )) // Slave index in i_pselx
    u_apb_ps2_controller                       //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Clocks and resets                   // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_pclk         ( i_clk             ), // [ 1] APB clock
        .i_presetn      ( w_rst_n           ), // [ 1] Active-low asynchronous reset
        //-------------------------------------//----------------------------------------
        // APB interface                       // Size & Descriptions
        //-------------------------------------//---------------------------------------
        .i_paddr        ( w_apb_paddr       ), // [24] APB address
        .i_pprot        ( w_apb_pprot       ), // [ 3] APB protection bits (unused)
        .i_pselx        ( w_apb_ps2_psel    ), // [ 1] APB select bus
        .i_penable      ( w_apb_penable     ), // [ 1] APB enable (access phase)
        .i_pwrite       ( w_apb_pwrite      ), // [ 1] APB direction (1=write)
        .i_pwdata       ( w_apb_pwdata      ), // [32] APB write data
        .i_pstrb        ( w_apb_pstrb       ), // [ 4] APB write strobes (unused)
        .o_pready       ( w_apb_ps2_pready  ), // [ 1] APB ready
        .o_prdata       ( w_apb_ps2_prdata  ), // [32] APB read data
        .o_pslverr      ( w_apb_ps2_pslverr ), // [ 1] APB slave error
        //-------------------------------------//----------------------------------------
        // PS/2 interface                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_ps2_clk      ( ps2_clk           ), // [ 1] PS/2 clock input
        .i_ps2_data     ( ps2_dat           ), // [ 1] PS/2 data input
        .o_irq          (                   ));// [ 1] Interrupt request output

    //-----------------------------------------------------------------------------------
    // 640 x 480 60Hz VGA timing, 25 MHz pixel clock (40 ns/clock)
    //
    // Horizontal (one line = 800 pixel clocks = 32.00 us)
    //   Symbol | Parameter    | Pixel Clocks | Time
    //   -------|--------------|-------------:|---------
    //   Tdisp  | Display time |          640 | 25.60 us
    //   Tfp    | Front porch  |           16 |  0.64 us
    //   Tpw    | Sync pulse   |           96 |  3.84 us
    //   Tbp    | Back porch   |           48 |  1.92 us
    //   Ttot   | Total line   |          800 | 32.00 us
    //
    // Vertical (one frame = 525 lines = 16.80 ms, ~59.5 Hz refresh)
    //   Symbol | Parameter    |        Lines | Time
    //   -------|--------------|-------------:|----------
    //   Tdisp  | Display time |          480 | 15.360 ms
    //   Tfp    | Front porch  |           10 |  0.320 ms
    //   Tpw    | Sync pulse   |            2 | 64.000 us
    //   Tbp    | Back porch   |           33 |  1.056 ms
    //   Ttot   | Total frame  |          525 | 16.800 ms
    //
    apb_vga
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .D              ( 32                ), // APB data bus width (bits)
        .A              ( 16                ), // APB address bus width (bits)
        .O              ( 1                 ), // APB slave select width (number of slaves)
        .I              ( 0                 ), // APB slave index
        .H_ACTIVE       ( 640               ), // VGA horizontal active pixels
        .V_ACTIVE       ( 480               ), // VGA vertical active pixels
        .MAX_W          ( 640               ), // maximum horizontal pixels
        .MAX_H          ( 480               )) // maximum vertical pixels
    u_apb_vga
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_pclk         ( i_clk             ), // [ 1] APB clock
        .i_presetn      ( w_rst_n           ), // [ 1] APB reset (active low)
        //-------------------------------------//----------------------------------------
        // APB interface                       // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_paddr        ( w_apb_paddr       ), // [24] APB address bus
        .i_pprot        ( w_apb_pprot       ), // [ 3] APB protection type (ignored)
        .i_pselx        ( w_apb_vga_psel    ), // [ 1] APB slave select (one-hot)
        .i_penable      ( w_apb_penable     ), // [ 1] APB enable
        .i_pwrite       ( w_apb_pwrite      ), // [ 1] APB write enable 
        .i_pwdata       ( w_apb_pwdata      ), // [32] APB write data bus
        .i_pstrb        ( w_apb_pstrb       ), // [ 4] APB write strobes (byte enables)
        .o_pready       ( w_apb_vga_pready  ), // [ 1] APB ready
        .o_prdata       ( w_apb_vga_prdata  ), // [32] APB read data bus
        .o_pslverr      ( w_apb_vga_pslverr ), // [ 1] APB slave error
        .i_red          ( '0                ), // [ 8] VGA red input
        .i_green        ( '0                ), // [ 8] VGA green input
        .i_blue         ( '0                ), // [ 8] VGA blue input
        //-------------------------------------//----------------------------------------
        // VGA interface                       // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .o_vga_r        ( w_vga_r           ), // [10] VGA red output
        .o_vga_g        ( w_vga_g           ), // [10] VGA green output
        .o_vga_b        ( w_vga_b           ), // [10] VGA blue output
        .o_hsync        ( vga_hsync         ), // [ 1] VGA horizontal sync output
        .o_vsync        ( vga_vsync         ), // [ 1] VGA vertical sync output
        .o_vga_sync     (                   ), // [ 1] VGA sync output
        .o_vga_blank    (                   ), // [ 1] VGA blank output
        .o_vga_clock    (                   )); // [ 1] VGA clock output

    // apb_vga's channels are 10-bit; take the top 8 as the RGB888 source.
    vga_rgb888_to_rgb332 u_vga_rgb888_to_rgb332//------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // 24-bit RGB input                    // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .i_red          ( w_vga_r[9:2]      ), // [ 8] 8-bit red channel
        .i_green        ( w_vga_g[9:2]      ), // [ 8] 8-bit green channel
        .i_blue         ( w_vga_b[9:2]      ), // [ 8] 8-bit blue channel
        //-------------------------------------//------------------------------------------
        // 8-bit RGB output (3/3/2)            // Size & Descriptions
        //-------------------------------------//------------------------------------------
        .o_red          ( vga_r             ), // [ 3] 3-bit red channel
        .o_green        ( vga_g             ), // [ 3] 3-bit green channel
        .o_blue         ( vga_b             ));// [ 2] 2-bit blue channel

endmodule : fpga_top
`default_nettype wire
