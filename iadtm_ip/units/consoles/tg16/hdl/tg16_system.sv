//---------------------------------------------------------------------------------------
// File Name: tg16_system.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: TurboGrafx-16 System Module
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_system
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter ROM_HEX = "../../../../iadtm_ip/units/consoles/tg16/sw/huc6280_system_smoke.hex",
    parameter bit CARTRIDGE_ENA = 1'b0,
    parameter bit EXTERNAL_CART_ENA = 1'b0,
    parameter CARTRIDGE_HEX = "",
    parameter integer TIMER_PRESCALE_CYCLES = 3072
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_clk,               // System Clock
    input  wire        i_rst_n,              // Asynchronous Reset (Active Low)
    //--------------------------------------//-------------------------------------------
    // System Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_ready,             // CPU Ready Signal
    input  wire        i_irq1_n,            // CPU IRQ1 (Active Low)
    input  wire        i_irq2_n,            // CPU IRQ2 (Active Low)
    input  wire        i_nmi_n,             // CPU NMI (Active Low)
    //--------------------------------------//-------------------------------------------
    // System I/O Signals                   // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [7:0]  i_controller,        // Controller Port Inputs
    input  wire [7:0]  i_video_rdat,        // Video Data Bus Inputs
    output wire [7:0]  o_gpio,              // GPIO Bus Outputs
    //--------------------------------------//-------------------------------------------
    // System Memory Signals                // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [20:0] o_phy_adr,           // CPU Physical Address Bus
    output wire        o_rd_n,              // CPU Read Signal (Active Low)
    output wire        o_wr_n,              // CPU Write Signal (Active Low)
    output wire        o_video_acc,         // Video Access Signal
    output wire        o_video_vdc_sel,     // Video VDC Select Signal
    output wire        o_video_wr,          // Video Write Signal
    output wire [2:0]  o_video_adr,         // Video Address Bus
    output wire [7:0]  o_video_wdat,        // Video Write Data Bus
    output wire [20:0] o_cart_adr,          // External Cartridge Address Bus
    output wire        o_cart_cs_n,         // External Cartridge Chip Select (Active Low)
    output wire        o_cart_rd_n,         // External Cartridge Read (Active Low)
    output wire        o_cart_wr_n,         // External Cartridge Write (Active Low)
    output wire [7:0]  o_cart_wdat,         // External Cartridge Write Data Bus
    input  wire [7:0]  i_cart_rdat,         // External Cartridge Read Data Bus
    input  wire        i_cart_ready,        // External Cartridge Ready Signal
    output wire        o_sync,              // CPU Sync Signal
    output wire        o_high_speed,        // CPU High Speed Signal
    output wire [9:0]  o_audio,             // Audio Bus
    output wire [7:0]  o_debug_wram0,       // Debug Work RAM 0
    output wire [7:0]  o_debug_wram1        // Debug Work RAM 1
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    wire  [7:0] w_boot_rom_rdat;            // Boot ROM Read Data
    wire  [7:0] w_cart_rom_rdat;            // Internal Cartridge ROM Read Data
    wire  [7:0] w_cart_rdat;                // Selected Cartridge Read Data
    wire  [7:0] w_work_ram_rdat;            // Work RAM Read Data
    tri   [7:0] w_dat_bus;                 // CPU Data Bus
    wire        w_memory_clk;               // Memory Clock
    wire        w_cpu_ena;               // CPU Enable Signal
    wire        w_boot_rom_sel;             // Boot ROM Selected Signal
    wire        w_cart_sel;                 // Cartridge Selected Signal
    wire        w_work_ram_sel;             // Work RAM Selected Signal
    wire        w_vdc_sel;                  // VDC Selected Signal
    wire        w_vce_sel;                  // VCE Selected Signal
    wire        w_external_cart_cycle;       // External Cartridge Cycle Active
    logic [3:0] r_cpu_phase;                // CPU Phase Register

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_boot_rom_sel = !CARTRIDGE_ENA &&
                                 (o_phy_adr[20:13] == 8'h00);
    assign w_cart_sel = CARTRIDGE_ENA && !w_work_ram_sel &&
                             !(o_phy_adr[20:13] == 8'hFF &&
                               o_phy_adr[12:0] <= 13'h07FF);
    assign w_work_ram_sel = (o_phy_adr[20:13] >= 8'hF8) &&
                                 (o_phy_adr[20:13] <= 8'hFB);
    assign w_vdc_sel = (o_phy_adr[20:10] == 11'h7F8);
    assign w_vce_sel = (o_phy_adr[20:10] == 11'h7F9);
    assign w_external_cart_cycle = CARTRIDGE_ENA && EXTERNAL_CART_ENA && w_cart_sel;
    assign w_memory_clk = ~i_clk;
    assign w_cpu_ena = (r_cpu_phase == 4'd0) ||
                          (o_high_speed && ((r_cpu_phase == 4'd3) ||
                                            (r_cpu_phase == 4'd6) ||
                                            (r_cpu_phase == 4'd9)));

    assign w_dat_bus = !o_rd_n ?
                        (w_boot_rom_sel ? w_boot_rom_rdat :
                         w_cart_sel ? w_cart_rdat :
                         w_work_ram_sel ? w_work_ram_rdat :
                         (w_vdc_sel || w_vce_sel) ? i_video_rdat :
                         8'hEA) : 8'hZZ;
    assign w_cart_rdat = EXTERNAL_CART_ENA ? i_cart_rdat : w_cart_rom_rdat;
    assign o_video_acc = w_cpu_ena &&
                            (w_vdc_sel || w_vce_sel) &&
                            (!o_rd_n || !o_wr_n);
    assign o_video_vdc_sel = w_vdc_sel;
    assign o_video_wr = !o_wr_n;
    assign o_video_adr = o_phy_adr[2:0];
    assign o_video_wdat = w_dat_bus;
    assign o_cart_adr = o_phy_adr;
    assign o_cart_cs_n = ~w_external_cart_cycle;
    assign o_cart_rd_n = ~(w_external_cart_cycle && o_wr_n);
    assign o_cart_wr_n = ~(w_external_cart_cycle && !o_wr_n);
    assign o_cart_wdat = !o_wr_n ? w_dat_bus : 8'h00;

    `ifdef VERILATOR
    assign o_debug_wram0 = u_work_ram.mem[0];
    assign o_debug_wram1 = u_work_ram.mem[1];
`else
    assign o_debug_wram0 = 8'h00;
    assign o_debug_wram1 = 8'h00;
`endif


    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n)
            r_cpu_phase <= 4'd0;
        else if (r_cpu_phase == 4'd11)
            r_cpu_phase <= 4'd0;
        else
            r_cpu_phase <= r_cpu_phase + 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Paramweters                             // Descriptions
        //-----------------------------------------//------------------------------------
        .D                    ( 8               ), // Data Width
        .N                    ( 8192            ), // Memory Depth
        .A                    ( 13              ), // Address Width
        .REGISTERED           ( 1'b1            ), // Registered Output
        .MEM_INIT_FILE        ( ROM_HEX         )) // Initialization File
    u_boot_rom                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk                ( w_memory_clk    ), // [ 1] Memory Clock
        .i_rst_n               ( 1'b1            ), // [ 1] Asynchronous Reset (Active Low)
        //-----------------------------------------//------------------------------------
        // Port A Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_wadr               ( 13'd0           ), // [13] Write Address
        .i_wena               ( 1'b0            ), // [ 1] Write Enable (Active High)
        .i_wstrb              ( 1'b0            ), // [ 1] Write Strobe (Active High)
        .i_wdat               ( 8'd0            ), // [ 8] Write Data
        //-----------------------------------------//------------------------------------
        // Port B Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_radr               ( o_phy_adr       ), // [13] Read Address
        .i_rena               ( 1'b1            ), // [ 1] Read Enable (Active High)
        .i_rstrb              ( 1'b1            ), // [ 1] Read byte enable (READ_STRB=0: unused)
        .i_einj_mask          ( 8'd0            ), // [ 8] Error injection mask (INJECT_PORT=0: unused)
        .o_rdat               ( w_boot_rom_rdat ));// [ 8] Read Data

    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                    ( 8               ), // Data Width
        .N                    ( 8192            ), // Memory Depth
        .A                    ( 13              ), // Address Width
        .REGISTERED           ( 1'b1            )) // Registered Output
    u_work_ram                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk                ( w_memory_clk    ), // [ 1] Memory Clock
        .i_rst_n               ( 1'b1            ), // [ 1] Asynchronous Reset (Active Low)
        //-----------------------------------------//------------------------------------
        // Port A Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_wadr               ( o_phy_adr       ), // [13] Write Address
        .i_wena               (!o_wr_n &&          // [ 1] Write Enable (Active High)
                                w_work_ram_sel  ), //
        .i_wstrb              ( 1'b1            ), // [ 1] Write Strobe (Active High)
        .i_wdat               ( w_dat_bus      ), // [ 8] Write Data
        .i_radr               ( o_phy_adr       ), // [13] Read Address
        .i_rena               ( 1'b1            ), // [ 1] Read Enable (Active High)
        .i_rstrb              ( 1'b1            ), // [ 1] Read byte enable (READ_STRB=0: unused)
        .i_einj_mask          ( 8'd0            ), // [ 8] Error injection mask (INJECT_PORT=0: unused)
        .o_rdat               ( w_work_ram_rdat ));// [ 8] Read Data

    generate
        if (CARTRIDGE_ENA && !EXTERNAL_CART_ENA) begin : GEN_CART_ROM
            simple_dual_port_memory
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .D            ( 8               ), // Data Width
                .N            ( 2097152         ), // Number of Elements in the ROM
                .A            ( 21              ), // Address Width
                .REGISTERED   ( 1'b0            ), // Output Not Registered
                .MEM_INIT_FILE( CARTRIDGE_HEX   )) // Initialization File
            u_cart_rom                             //------------------------------------
            (   //---------------------------------//------------------------------------
                // Global Signals                  // Size & Descriptions
                //---------------------------------//------------------------------------
                .i_clk        ( i_clk           ), // [ 1] Memory Clock
                .i_rst_n       ( 1'b1            ), // [ 1] Asynchronous Reset (Active Low)
                //---------------------------------//------------------------------------
                // Port A Signals                  // Size & Descriptions
                //---------------------------------//------------------------------------
                .i_wadr       ( 21'd0           ), // [21] Write Address
                .i_wena       ( 1'b0            ), // [ 1] Write Enable (Active High)
                .i_wstrb      ( 1'b0            ), // [ 1] Write Strobe (Active High)
                .i_wdat       ( 8'd0            ), // [ 8] Write Data
                //---------------------------------//------------------------------------
                // Port B Signals                  // Size & Descriptions
                //  -------------------------------//------------------------------------
                .i_radr       ( o_phy_adr       ), // [21] Read Address
                .i_rena       ( 1'b1            ), // [ 1] Read Enable (Active High)
                .i_rstrb      ( 1'b1            ), // [ 1] Read byte enable (READ_STRB=0: unused)
                .i_einj_mask  ( 8'd0            ), // [ 8] Error injection mask (INJECT_PORT=0: unused)
                .o_rdat       ( w_cart_rom_rdat ));// [ 8] Read Data
        end
        else begin : GEN_CART_ROM_UNUSED
            assign w_cart_rom_rdat = 8'hEA;
        end
    endgenerate

    huc6280
    #(  //-----------------------------------------//-------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//-------------------------------
        .TIMER_PRESCALE_CYCLES( TIMER_PRESCALE_CYCLES )) // Timer Prescale Cycles
    u_cpu                                          //-------------------------------
    (   //-----------------------------------------//-------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//-------------------------------
        .i_clk                ( i_clk           ), // [ 1] System Clock
        .o_clk_n              (                 ), // [ 1] Inverted System Clock
        .i_rst_n               ( i_rst_n          ), // [ 1] Asynchronous Reset (Active Low)
        //-----------------------------------------//-------------------------------
        // CPU Signals                             // Size & Descriptions
        //-----------------------------------------//-------------------------------
        .o_cer_n              (                 ), // [ 1] CPU Clock Enable (Active Low)
        .o_ce7_n              (                 ), // [ 1] CPU Clock Enable (Active Low)
        .o_cek_n              (                 ), // [ 1] CPU Clock Enable (Active Low)
        .o_adr                ( o_phy_adr       ), // [21] CPU Physical Address Bus
        .t_dat                ( w_dat_bus      ), // [ 8] CPU Data Bus
        .o_rd_n               ( o_rd_n          ), // [ 1] CPU Read Signal (Active Low)
        .o_wr_n               ( o_wr_n          ), // [ 1] CPU Write Signal (Active Low)
        .i_gpi                ( i_controller    ), // [ 8] CPU General Purpose Inputs
        .o_gpo                ( o_gpio          ), // [ 8] CPU General Purpose Outputs
        .i_irq1_n             ( i_irq1_n        ), // [ 1] CPU IRQ1 (Active Low)
        .i_irq2_n             ( i_irq2_n        ), // [ 1] CPU IRQ2 (Active Low)
        .i_nmi_n              ( i_nmi_n         ), // [ 1] CPU NMI (Active Low)
        .i_eat                ( 4'hF            ), //  [ 4] CPU EAT Inputs
        .o_hsm                ( o_high_speed    ), // [ 1] CPU High Speed Mode
        .o_sync               ( o_sync          ), // [ 1] CPU Sync Signal
        .o_audio              ( o_audio         ), // [10] CPU Audio Bus
        .i_rdy                ( w_cpu_ena          // [ 1] CPU Ready Signal (Active High)
                    && i_ready
                    && (!w_external_cart_cycle || i_cart_ready) ));//

endmodule : tg16_system
`default_nettype wire
