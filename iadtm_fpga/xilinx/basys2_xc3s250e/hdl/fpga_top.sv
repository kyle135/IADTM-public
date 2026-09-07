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

    // u_mos_6502 drives the APB peripherals below through u_apb_io_decoder.
    // LEDs mirror switches (not CPU-visible); VGA stays black until firmware
    // writes a background color through apb_vga's CONTROL/BGCOLOR registers.
    assign led = sw;

    wire       w_rst_n = ~btn[3];      // Active-low reset (btn[3], board convention)
    wire [3:0] w_seg_dig;              // Digit-select, one-hot active-low
    wire [7:0] w_seg_seg;              // Segment cathodes: [7]=dp [6:0]=gfedcba
    wire [9:0] w_vga_r;                // apb_vga red channel (10-bit)
    wire [9:0] w_vga_g;                // apb_vga green channel (10-bit)
    wire [9:0] w_vga_b;                // apb_vga blue channel (10-bit)

    // Unpack the generic dig/seg bus onto the board's per-pin anode/cathode nets.
    assign o_seg_an              = w_seg_dig;
    assign {o_seg_dp,
            o_seg_cg, o_seg_cf, o_seg_ce, o_seg_cd,
            o_seg_cc, o_seg_cb, o_seg_ca} = w_seg_seg;

    // Shared APB bus fanned out to all three I/O peripherals by u_apb_io_decoder.
    wire [15:0] w_apb_paddr;
    wire [ 2:0] w_apb_pprot;
    wire        w_apb_penable;
    wire        w_apb_pwrite;
    wire [31:0] w_apb_pwdata;
    wire [ 3:0] w_apb_pstrb;
    wire        w_apb_seg_psel;
    wire [31:0] w_apb_seg_prdata;
    wire        w_apb_seg_pready;
    wire        w_apb_seg_pslverr;
    wire        w_apb_ps2_psel;
    wire [31:0] w_apb_ps2_prdata;
    wire        w_apb_ps2_pready;
    wire        w_apb_ps2_pslverr;
    wire        w_apb_vga_psel;
    wire [31:0] w_apb_vga_prdata;
    wire        w_apb_vga_pready;
    wire        w_apb_vga_pslverr;
    wire [31:0] w_apb_prdata;       // muxed read data back to the 6502 (byte 0 used)

    //-----------------------------------------------------------------------------------
    // mos_6502 + RAM/ROM/APB memory map (16-bit address space):
    //   $0000-$07FF RAM (2 KB)   $2000-$22FF I/O (APB, 256 B/peripheral)   $FF00-$FFFF ROM (256 B)
    //-----------------------------------------------------------------------------------
    wire [15:0] w_cpu_adr;
    wire [ 7:0] w_cpu_dat_o;         // CPU write data
    reg  [ 7:0] w_cpu_dat_i;         // CPU read data (muxed below)
    wire        w_cpu_rd_wr_n;       // 1=read, 0=write

    wire        w_sel_ram    = (w_cpu_adr[15:11] == 5'b0_0000);       // $0000-$07FF
    wire        w_sel_rom    = (w_cpu_adr[15:8]  == 8'hFF);           // $FF00-$FFFF
    wire        w_sel_periph = (w_cpu_adr[15:10] == 6'b00_1000);      // $2000-$23FF

    reg  [7:0] r_ram [0:2047];        // 2 KB RAM (zero page, stack, variables)
    reg  [7:0] r_rom_byte;            // Boot ROM read data (combinational lookup below)
    integer    i;                     // RAM zero-init loop index

    // mos_6502's internal control-unit -> register-file path doesn't close timing
    // at 50 MHz (measured ~47 ns); halve it, same as the SMS/TG16/NES targets do
    // for their own 8-bit CPUs.
    reg r_cpu_clk_div = 1'b0;
    always @(posedge i_clk or negedge w_rst_n) begin
        if (!w_rst_n) r_cpu_clk_div <= 1'b0;
        else          r_cpu_clk_div <= ~r_cpu_clk_div;
    end
    wire w_cpu_clk = r_cpu_clk_div;

    initial begin
        for (i = 0; i < 2048; i = i + 1)
            r_ram[i] = 8'h00;
    end

    always @(posedge w_cpu_clk) begin
        if (w_sel_ram && !w_cpu_rd_wr_n)
            r_ram[w_cpu_adr[10:0]] <= w_cpu_dat_o;
    end

    // Minimal demo program: increments a zero-page counter and displays it on the
    // low byte of the 7-segment VALUE register, with a busy-wait delay between updates.
    always @(*) begin : ROM_LOOKUP
        case (w_cpu_adr[7:0])
            8'h00: r_rom_byte = 8'hA2; // START:  LDX #$FF
            8'h01: r_rom_byte = 8'hFF;
            8'h02: r_rom_byte = 8'h9A; //         TXS
            8'h03: r_rom_byte = 8'hE6; // LOOP:   INC $00
            8'h04: r_rom_byte = 8'h00;
            8'h05: r_rom_byte = 8'hA5; //         LDA $00
            8'h06: r_rom_byte = 8'h00;
            8'h07: r_rom_byte = 8'h8D; //         STA $2000 (seven_segment VALUE)
            8'h08: r_rom_byte = 8'h00;
            8'h09: r_rom_byte = 8'h20;
            8'h0A: r_rom_byte = 8'hA0; //         LDY #$00
            8'h0B: r_rom_byte = 8'h00;
            8'h0C: r_rom_byte = 8'hA2; // DELAY1: LDX #$00
            8'h0D: r_rom_byte = 8'h00;
            8'h0E: r_rom_byte = 8'hCA; // DELAY2: DEX
            8'h0F: r_rom_byte = 8'hD0; //         BNE DELAY2
            8'h10: r_rom_byte = 8'hFD;
            8'h11: r_rom_byte = 8'h88; //         DEY
            8'h12: r_rom_byte = 8'hD0; //         BNE DELAY1
            8'h13: r_rom_byte = 8'hF8;
            8'h14: r_rom_byte = 8'h4C; //         JMP LOOP
            8'h15: r_rom_byte = 8'h03;
            8'h16: r_rom_byte = 8'hFF;
            8'hFA: r_rom_byte = 8'h00; // NMI vector   -> $FF00
            8'hFB: r_rom_byte = 8'hFF;
            8'hFC: r_rom_byte = 8'h00; // RESET vector -> $FF00
            8'hFD: r_rom_byte = 8'hFF;
            8'hFE: r_rom_byte = 8'h00; // IRQ/BRK vector -> $FF00
            8'hFF: r_rom_byte = 8'hFF;
            default: r_rom_byte = 8'h00;
        endcase
    end

    // Read data mux: ROM, RAM, APB peripherals, or open bus. The RAM array read is
    // pulled out into its own continuous assign so no memory-array indexing appears
    // inside a combinational always block (XST's implicit-sensitivity-list parser
    // rejects that combination).
    wire [7:0] w_ram_rdata = r_ram[w_cpu_adr[10:0]];

    always @(*) begin : CPU_READ_MUX
        if (w_sel_rom)         w_cpu_dat_i = r_rom_byte;
        else if (w_sel_ram)    w_cpu_dat_i = w_ram_rdata;
        else if (w_sel_periph) w_cpu_dat_i = w_apb_prdata[7:0];
        else                   w_cpu_dat_i = 8'h00;
    end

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
        .i_rst_n        ( w_rst_n           ), // [ 1] Active-low asynchronous reset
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
        .o_vga_r        ( w_vga_r           ), // [ 8] VGA red output
        .o_vga_g        ( w_vga_g           ), // [ 8] VGA green output
        .o_vga_b        ( w_vga_b           ), // [ 8] VGA blue output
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
