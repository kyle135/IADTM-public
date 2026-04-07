`timescale 1ns / 1ps
//============================================================================
// HVS HYVISION PCIE-OPT01 REV F — XC7K70TFBG676
// Quad-Core MIPS32 SoC
//
// Architecture:
//   4x mips32_1 cores, each with:
//     - AHB-Lite instruction port → per-core L1 I-cache → shared I-bus arbiter
//     - AHB-Lite data port → shared D-bus arbiter
//   PCIe Gen2 x4 endpoint → TLP-to-AHB bridge → D-bus arbiter (5th master)
//   D-bus arbiter (5 masters) → AHB address decoder → boot ROM / peripherals / DDR2
//   I-bus arbiter (4 masters) → DDR2 (I-cache miss path)
//   Both arbiters share the DDR2 via the AHB-to-MIG bridge
//   SFP optical (gtwizard_0_exdes) — standalone CPRI test
//
// Memory map:
//   0x0000_0000 .. 0x0000_FFFF  Boot ROM (64 KB BRAM)
//   0x1000_0000 .. 0x1000_FFFF  Peripherals (UART, timer, mailbox)
//   0x8000_0000 .. 0x8FFF_FFFF  DDR2 256 MB (shared, all cores + PCIe)
//
// Resource budget (estimated):
//   4x mips32_1     ~24,000 LUTs    0 BRAM
//   4x L1 I-cache   ~800 LUTs       8 BRAM
//   Arbiters+decode ~1,200 LUTs     0 BRAM
//   AHB-to-MIG      ~600 LUTs       1 BRAM
//   PCIe TLP bridge ~2,000 LUTs     2 BRAM
//   MIG controller  ~3,000 LUTs     5 BRAM
//   Boot ROM + UART ~500 LUTs       4 BRAM
//   Total           ~32,000 LUTs   20 BRAM
//   Available       ~41,000 LUTs  135 BRAM
//============================================================================

import mips32_1_hdl_pkg::*;

module quad_mips32_soc (

    // ---- Clocks ----
    input  wire        sys_clk_50m,
    input  wire        sys_clk_200m_p,
    input  wire        sys_clk_200m_n,
    // Peripherals
    wire            peri_HSEL, peri_HWRITE, peri_HREADY;
    wire [    1:0] peri_HTRANS;
    wire [    2:0] peri_HSIZE;
    wire [A  -1:0] peri_HADDR;
    wire [D  -1:0] peri_HWDATA, peri_HRDATA;
);

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int A = 32;
    localparam int D = 32;

    //-----------------------------------------------------------------------------------
    // Internal signals
    //-----------------------------------------------------------------------------------
    // Per-core AHB signals (instruction)           //-----------------------------------
    wire [4  -1:0] w_core_HSEL;                     // One-hot select for each core's instruction port
    wire [4  -1:0] w_core_HWRITE;                   // Write enable (should be 0 for instruction port)
    wire [4*2-1:0] w_core_HTRANS;                   // Transfer type for each core's instruction port
    wire [4*3-1:0] w_core_HSIZE;                    // Transfer size for each core's instruction port
    wire [4*4-1:0] w_core_HPROT;                    // Protection type for each core's instruction port
    wire [4*A-1:0] w_core_HADDR;                    // Address for each core's instruction port
    wire [4*D-1:0] w_core_HWDATA;                   // Write data for each core's instruction port
    wire [4*D-1:0] w_core_HRDATA;                   // Read data for each core's instruction port
    wire [4     -1:0] w_core_HREADY;                // Ready signal for each core's instruction port
    // Per-core AHB signals (data)                  //-----------------------------------
    wire [4  -1:0] w_data_HSEL;                     // One-hot select for each core's data port
    wire [4  -1:0] w_data_HWRITE;                   // Write enable for each core's data port
    wire [4*2-1:0] w_data_HTRANS;                   // Transfer type for each core's data port
    wire [4*3-1:0] w_data_HSIZE;                    // Transfer size for each core's data port
    wire [4*4-1:0] w_data_HPROT;                    // Protection type for each core's data port
    wire [4*A-1:0] w_data_HADDR;                    // Address for each core's data port
    wire [4*D-1:0] w_data_HWDATA;                   // Write data for each core's data port
    wire [4*D-1:0] w_data_HRDATA;                   // Read data for each core's data port
    wire [4  -1:0] w_data_HREADY;                   // Ready signal for each core's data port
    // Boot ROM                                     //-----------------------------------------------
    wire           w_boot_HSEL;                     // One-hot select for boot ROM (from address decoder)
    wire           w_boot_HWRITE;                   // Write enable for boot ROM (from address decoder, should be 0)
    wire           w_boot_HREADY;                   // Ready signal for boot ROM (to address decoder)
    wire [    1:0] w_boot_HTRANS;                   // Transfer type for boot ROM (from address decoder)
    wire [    2:0] w_boot_HSIZE;                    // Transfer size for boot ROM (from address decoder)
    wire [A  -1:0] w_boot_HADDR;                    // Address for boot ROM (from address decoder)
    wire [D  -1:0] w_boot_HWDATA;                   // Write data for boot ROM (from address decoder, should be 0)
    wire [D  -1:0] w_boot_HRDATA;                   // Read data for boot ROM (to address decoder)
    // Instruction bus arbiter (4 cores → 1 slave)  //-----------------------------------------------
    wire           w_carb_HSEL;                     // One-hot select for instruction bus arbiter (from arbiter, should be 1 when any core is granted access)
    wire           w_carb_HWRITE;                   // Write enable for instruction bus arbiter (should be 0 for instruction port)
    wire           w_carb_HREADY;                   // Ready signal for instruction bus arbiter (to arbiter)
    wire [    1:0] w_carb_HTRANS;                   // Transfer type for instruction bus arbiter (from arbiter)
    wire [    2:0] w_carb_HSIZE;                    // Transfer size for instruction bus arbiter (from arbiter)
    wire [    3:0] w_carb_HPROT;                    // Protection type for instruction bus arbiter (from arbiter)
    wire [A  -1:0] w_carb_HADDR;                    // Address for instruction bus arbiter (from arbiter)
    wire [D  -1:0] w_carb_HWDATA;                   // Write data for instruction bus arbiter (from arbiter, should be 0 for instruction port)
    wire [D  -1:0] w_carb_HRDATA;                   // Read data for instruction bus arbiter (to arbiter)
    // Data bus arbiter (4 cores → 1 slave)         //-----------------------------------------------
    wire           w_darb_HSEL;                     // One-hot select for data bus arbiter (from arbiter, should be 1 when any core or PCIe is granted access)
    wire           w_darb_HWRITE;                   // Write enable for data bus arbiter (from arbiter, should be 1 for data port when any core or PCIe is granted access)
    wire           w_darb_HREADY;                   // Ready signal for data bus arbiter (to arbiter)
    wire [    1:0] w_darb_HTRANS;                   // Transfer type for data bus arbiter (from arbiter)
    wire [    2:0] w_darb_HSIZE;                    // Transfer size for data bus arbiter (from arbiter)
    wire [    3:0] w_darb_HPROT;                    // Protection type for data bus arbiter (from arbiter)
    wire [A  -1:0] w_darb_HADDR;                    // Address for data bus arbiter (from arbiter)
    wire [D  -1:0] w_darb_HWDATA;                   // Write data for data bus arbiter (from arbiter) 
    wire [D  -1:0] w_darb_HRDATA;                   // Read data for data bus arbiter (to arbiter)

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    genvar ci;
    generate for (ci = 0; ci < N_COR; ci = ci + 1) begin : gen_core
        mips32_1
        #(  //-----------------------------------------//--------------------------------
            // Parameters                              // Descriptions
            //-----------------------------------------//--------------------------------
            .A       ( A                            ), // Address width
            .D       ( D                            )) // Data width    
        u_core                                         //--------------------------------
        (   //-----------------------------------------//--------------------------------
            // Global Signals                          // Size & Descriptions
            //-----------------------------------------//--------------------------------
            .clk     ( sys_clk                      ), // [  1] System clock
            .rstn    ( sys_rstn                     ), // [  1] Active-low reset
            //-----------------------------------------//--------------------------------
            // AHB Instruction port                    // Size & Descriptions
            //-----------------------------------------//--------------------------------
            .i_HSEL  ( w_core_HSEL[ci]              ), // [  1] One-hot select for this core's instruction port
            .i_HWRITE( w_core_HWRITE[ci]            ), // [  1] Write enable for this core's instruction port (should be 0)
            .i_HTRANS( w_core_HTRANS[ci*2+:2]       ), // [  2] Transfer type for this core's instruction port
            .i_HSIZE ( w_core_HSIZE[ci*3+:3]        ), // [  3] Transfer size for this core's instruction port
            .i_HPROT ( w_core_HPROT[ci*4+:4]        ), // [  4] Protection control for this core's instruction port
            .i_HADDR ( w_core_HADDR[ci*A+:A]        ), // [  A] Address for this core's instruction port
            .i_HWDATA( w_core_HWDATA[ci*D+:D]       ), // [  D] Write data for this core's instruction port (should be 0)
            .i_HRDATA( w_core_HRDATA[ci*D+:D]       ), // [  D] Read data from slave for this core's instruction port
            .i_HREADY( w_core_HREADY[ci]            ), // [  1] Ready signal from slave for this core's instruction port
            //-----------------------------------------//--------------------------------
            // AHB Data port                           // Size & Descriptions
            //-----------------------------------------//--------------------------------
            .d_HSEL  ( w_core_data_HSEL[ci]         ), // [  1] One-hot select for this core's data port
            .d_HWRITE( w_core_data_HWRITE[ci]       ), // [  1] Write enable for this core's data port
            .d_HTRANS( w_core_data_HTRANS[ci*2+:2]  ), // [  2] Transfer type for this core's data port
            .d_HSIZE ( w_core_data_HSIZE[ci*3+:3]   ), // [  3] Transfer size for this core's data port
            .d_HPROT ( w_core_data_HPROT[ci*4+:4]   ), // [  4] Protection control for this core's data port
            .d_HADDR ( w_w_core_data_HADDR[ci*A+:A] ), // [  A] Address for this core's data port
            .d_HWDATA( w_w_core_data_HWDATA[ci*D+:D]), // [  D] Write data for this core's data port
            .d_HRDATA( w_w_core_data_HRDATA[ci*D+:D]), // [  D] Read data from slave for this core's data port
            .d_HREADY( w_w_core_data_HREADY[ci]     ));// [  1] Ready signal from slave for this core's data port
    end
    endgenerate

    ahb_arbiter
    #(  //---------------------------------------------//--------------------------------
        // Parameters                                  // Descriptions
        //---------------------------------------------//--------------------------------
        .N           ( 4                            ), // Number of masters (4 cores)
        .A           ( A                            ), // Address width
        .D           ( D                            )) // Data width
    u_i_arb                                            //
    (   //---------------------------------------------//--------------------------------
        // Global Signals                              // Size & Descriptions
        //---------------------------------------------//--------------------------------
        .clk         ( sys_clk                      ), // [  1] System clock
        .rstn        ( sys_rstn                     ), // [  1] Active-low reset
        //---------------------------------------------//--------------------------------
         // Master ports (4 cores)                     // Size & Descriptions
        //---------------------------------------------//--------------------------------`
        .m_HSEL      ( w_core_HSEL                  ), // [  4] One-hot select for each master (4 cores)
        .m_HWRITE    ( w_core_HWRITE                ), // [  4] Write enable for each master (should be 0 for instruction port)
        .m_HTRANS    ( w_core_HTRANS                ), // [  8] Transfer type for each master
        .m_HSIZE     ( w_core_HSIZE                 ), // [ 12] Transfer size for each master
        .m_HPROT     ( w_core_HPROT                 ), // [ 16] Protection control for each master
        .m_HADDR     ( w_core_HADDR                 ), // [128] Address for each master
        .m_HWDATA    ( w_core_HWDATA                ), // [128] Write data for each master (should be 0 for instruction port)
        .m_HRDATA    ( w_core_HRDATA                ), // [128] Read data from slave for each master
        .m_HREADY    ( w_core_HREADY                ), // [  4] Ready signal from slave for each master
        //---------------------------------------------//--------------------------------
        // Slave port (to DDR2)                        // Size & Descriptions
        //---------------------------------------------//--------------------------------
        .s_HSEL      ( w_carb_HSEL                  ), // [  1] Selected when any master is granted access
        .s_HWRITE    ( w_carb_HWRITE                ), // [  1] Write enable (should be 0 for instruction port)
        .s_HTRANS    ( w_carb_HTRANS                ), // [  2] Transfer type
        .s_HSIZE     ( w_carb_HSIZE                 ), // [  3] Transfer size
        .s_HPROT     ( w_carb_HPROT                 ), // [  4] Protection control
        .s_HADDR     ( w_carb_HADDR                 ), // [ 32] Address
        .s_HWDATA    ( w_carb_HWDATA                ), // [ 32] Write data (should be 0 for instruction port)
        .s_HRDATA    ( w_carb_HRDATA                ), // [ 32] Read data from slave
        .s_HREADY    ( w_carb_HREADY                ));// [  1] Ready signal from slave

    ahb_arbiter
    #(  //---------------------------------------------//--------------------------------
        // Parameters                                  // Descriptions
        //---------------------------------------------//--------------------------------
        .N           ( 4                            ), // Number of masters
        .A           ( A                            ), // Address width
        .D           ( D                            )) // Data width
    u_d_arb                                            //--------------------------------
    (   //---------------------------------------------//--------------------------------
        // Global Signals                              // Size & Descriptions
        //---------------------------------------------//--------------------------------
        .clk         ( sys_clk                      ), // [  1] System clock for the arbiter and all masters/slaves on the data bus
        .rstn        ( sys_rstn                     ), // [  1] Active-low reset for the arbiter and all masters/slaves on the data bus
        //---------------------------------------------//--------------------------------
         // Master ports (4 cores)                     // Size & Descriptions
        //---------------------------------------------//--------------------------------
        .m_HSEL      ( w_data_HSEL                   ), // [  4] One-hot select for each master (4 cores + 1 PCIe)
        .m_HWRITE    ( w_data_HWRITE                 ), // [  4] Write enable for each master
        .m_HTRANS    ( w_data_HTRANS                 ), // [  8] Transfer type for each master
        .m_HSIZE     ( w_data_HSIZE                  ), // [ 12] Transfer size for each master
        .m_HPROT     ( w_data_HPROT                  ), // [ 16] Protection control for each master
        .m_HADDR     ( w_data_HADDR                  ), // [ 64] Address for each master
        .m_HWDATA    ( w_data_HWDATA                 ), // [128] Write data for each master
        .m_HRDATA    ( w_data_HRDATA                 ), // [128] Read data from slave for each master
        .m_HREADY    ( w_data_HREADY                 ), // [  4] Ready signal from slave for each master
        //----------------------------------------------//------------------------------------
         // Slave port (to address decoder)             // Size & Descriptions
        //----------------------------------------------//------------------------------------
        .s_HSEL      ( w_darb_HSEL                   ), // [ 1] Selected when any master is granted access
        .s_HWRITE    ( w_darb_HWRITE                 ), // [ 1] Write enable
        .s_HTRANS    ( w_darb_HTRANS                 ), // [ 2] Transfer type
        .s_HSIZE     ( w_darb_HSIZE                  ), // [  3] Transfer size
        .s_HPROT     ( w_darb_HPROT                  ), // [  4] Protection control
        .s_HADDR     ( w_darb_HADDR                  ), // [  A] Address
        .s_HWDATA    ( w_darb_HWDATA                 ), // [  D] Write data
        .s_HRDATA    ( w_darb_HRDATA                 ), // [  D] Read data 
        .s_HREADY    ( w_darb_HREADY                 ));// [  1] Ready signal from slave



    ahb_decoder
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .A           ( A                             ), // Address width
        .D           ( D                             )) // Data width
    u_decoder
    (   //----------------------------------------------//-------------------------------
        // Master port (from data bus arbiter)          // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .m_HSEL(w_darb_HSEL), 
        .m_HWRITE(w_darb_HWRITE),
        .m_HTRANS(w_darb_HTRANS), 
        .m_HSIZE(w_darb_HSIZE),
        .m_HPROT(w_darb_HPROT), 
        .m_HADDR(w_darb_HADDR),
        .m_HWDATA(w_darb_HWDATA), 
        .m_HRDATA(w_darb_HRDATA),
        .m_HREADY(w_darb_HREADY),
        // Slave 0: Boot ROM
        .s0_HSEL(boot_HSEL), .s0_HWRITE(boot_HWRITE),
        .s0_HTRANS(boot_HTRANS), .s0_HSIZE(boot_HSIZE),
        .s0_HADDR(boot_HADDR), .s0_HWDATA(boot_HWDATA),
        .s0_HRDATA(boot_HRDATA), .s0_HREADY(boot_HREADY),
        // Slave 1: Peripherals
        .s1_HSEL(peri_HSEL), .s1_HWRITE(peri_HWRITE),
        .s1_HTRANS(peri_HTRANS), .s1_HSIZE(peri_HSIZE),
        .s1_HADDR(peri_HADDR), .s1_HWDATA(peri_HWDATA),
        .s1_HRDATA(peri_HRDATA), .s1_HREADY(peri_HREADY),
        // Slave 2: DDR2
        .s2_HSEL(ddr_d_HSEL), .s2_HWRITE(ddr_d_HWRITE),
        .s2_HTRANS(ddr_d_HTRANS), .s2_HSIZE(ddr_d_HSIZE),
        .s2_HADDR(ddr_d_HADDR), .s2_HWDATA(ddr_d_HWDATA),
        .s2_HRDATA(ddr_d_HRDATA), .s2_HREADY(ddr_d_HREADY)
    );

    // ================================================================
    // Boot ROM placeholder (BRAM, single-cycle)
    // ================================================================
    // TODO: Replace with proper AHB BRAM controller + init file
    assign boot_HRDATA = 32'h0000_0000;  // NOP (sll $0, $0, 0)
    assign boot_HREADY = 1'b1;

    // ================================================================
    // Peripherals placeholder
    // ================================================================
    // TODO: Add UART, timer, inter-core mailbox, core ID register
    assign peri_HRDATA = 32'h0000_0000;
    assign peri_HREADY = 1'b1;




endmodule
