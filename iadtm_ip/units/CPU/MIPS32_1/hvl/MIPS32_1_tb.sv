//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is 
//                  licensed under Creative Commons Attribution 4.0 International 
//
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
module MIPS32_1_tb;

    import uvm_pkg::*;
    import MIPS32_1_hvl_pkg::*;

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int  A = 32;         // Bit-Width of Address bus
    localparam int  D = 32;         // Bit-Width of Data busses
    localparam int  I = 16;         // Bit-Width of Immediate field
    localparam int  R = 32;         // General Purpose Register Count (removable param)
    localparam int  O = $clog2(R);  // Register Address bus width in bits.
    localparam int  N = 4096;       // Memory Size in words

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    // Global Signals               //---------------------------------------------------
    bit          clk;               // Core Clock
    bit          rstn;              // Asynchronous Reset, Synchronous Set (Active-Low)
    // AHB Interface                //---------------------------------------------------
    wire         i_HSEL;            // Select
    wire         i_HWRITE;          // Write Enable
    wire [  1:0] i_HTRANS;          // Transfer Type
    wire [  2:0] i_HSIZE;           // Burst Size
    wire [  3:0] i_HPROT;           // Protection
    wire [A-1:0] i_HADDR;           // Address
    wire [D-1:0] i_HWDATA;          // Write Data
    wire [D-1:0] i_HRDATA;          // Read Data
    wire         i_HREADY;          // Ready
    wire         d_HSEL;            // Select
    wire         d_HWRITE;          // Write Enable
    wire [  1:0] d_HTRANS;          // Transfer Type
    wire [  2:0] d_HSIZE;           // Burst Size
    wire [  3:0] d_HPROT;           // Protection
    wire [A-1:0] d_HADDR;           // Address
    wire [D-1:0] d_HWDATA;          // Write Data
    wire [D-1:0] d_HRDATA;          // Read Data
    wire         d_HREADY;          // Ready
    // Memory Interface             //---------------------------------------------------
    wire         i_mem_wena;        // Memory Write Enable
    wire [A-1:0] i_mem_addr;        // Memory Address
    wire [D-1:0] i_mem_wdat;        // Memory Write Data
    wire         i_mem_rena;        // Memory Read Enable
    wire [D-1:0] i_mem_rdat;        // Memory Read Data
    wire         d_mem_wena;        // Memory Write Enable
    wire [A-1:0] d_mem_addr;        // Memory Address
    wire [D-1:0] d_mem_wdat;        // Memory Write Data
    wire         d_mem_rena;        // Memory Read Enable
    wire [D-1:0] d_mem_rdat;        // Memory Read Data

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

	//-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    MIPS32_1
    #(  //---------------------------------//--------------------------------------------
        // Parameter(s)                    // Description(s)
        //---------------------------------//--------------------------------------------
        .A             ( A               ), // Address Bus Bit-Width of CPU
        .D             ( D               ), // Data Bus Bit-Width of CPU
        .I             ( I               ), // Immediate field Bit-Width of CPU
        .R             ( R               ), // Number of General Purpose Registers
        .O             ( O               )) // Address Bus Bit-Width of GPR
    MIPS32_1                                //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Global Signals                   // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .clk           ( clk             ), // [I][1] Core Clock
        .rstn          ( rstn            ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //----------------------------------//-------------------------------------------
        // AHB Instruction Interface        // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .i_HSEL        ( i_HSEL          ), // [O][1] Select
        .i_HWRITE      ( i_HWRITE        ), // [O][1] Write Enable
        .i_HTRANS      ( i_HTRANS        ), // [O][2] Transfer Type
        .i_HSIZE       ( i_HSIZE         ), // [O][3] Burst Size
        .i_HPROT       ( i_HPROT         ), // [O][4] Protection
        .i_HADDR       ( i_HADDR         ), // [O][A] Address
        .i_HWDATA      ( i_HWDATA        ), // [O][D] Write Data
        .i_HRDATA      ( i_HRDATA        ), // [I][D] Read Data
        .i_HREADY      ( i_HREADY        ), // [I][1] Ready
        //----------------------------------//-------------------------------------------
        // AHB Instruction Interface        // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .d_HSEL        ( i_HSEL          ), // [O][1] Select
        .d_HWRITE      ( i_HWRITE        ), // [O][1] Write Enable
        .d_HTRANS      ( i_HTRANS        ), // [O][2] Transfer Type
        .d_HSIZE       ( i_HSIZE         ), // [O][3] Burst Size
        .d_HPROT       ( i_HPROT         ), // [O][4] Protection
        .d_HADDR       ( i_HADDR         ), // [O][A] Address
        .d_HWDATA      ( i_HWDATA        ), // [O][D] Write Data
        .d_HRDATA      ( i_HRDATA        ), // [I][D] Read Data
        .d_HREADY      ( i_HREADY        ));// [I][1] Ready
  
    APBMemoryInterface
    #(  //----------------------------------//-------------------------------------------
        // Parameter(s)                     // Description(s)
        //----------------------------------//-------------------------------------------
        .N             ( N               ), // Width of Data bus in bits.
        .D             ( D               ), // Depth of memory
        .B             ( 4               ), // Number of byte lanes.
        .O             ( 4               ), // Width of Slave Select bus in bits.
        .I             ( 1               )) // ID of Slave for select line.
    u_DataMeory                                    //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Global Signals                   // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .pclk          ( clk             ), // [I][1] Clock
        .presetn       ( rstn            ), // [I][1] Reset (Active LOW)
        //----------------------------------//-------------------------------------------
        // Interface Signals                // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .paddr         ( d_HADDR         ), // [I][A] Address
        .pprot         ( d_HPROT         ), // [I][3] Protection type
        .pselx         ( d_HSEL          ), // [I][O] Select
        .penable       ( d_HTRANS        ), // [I][1] Enable
        .pwrite        ( d_HWRITE        ), // [I][1] Direction
        .pwdata        ( d_HWDATA        ), // [I][N] Write data
        // .pstrb         ( d_HSIZE         ), // [I][B] Write strobes
        .pready        ( d_HREADY        ), // [O][1] Ready
        .prdata        ( d_HRDATA        ), // [O][N] Read Data
        .pslverr       ( d_HSLVERR       ), // [O][1] Transfer failure
        //----------------------------------//-------------------------------------------
        // Memory Interface Signals         // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .mem_wena      ( d_mem_wena      ), // [O][1] Memory Write Enable
        .mem_addr      ( d_mem_addr      ), // [O][A] Memory Address
        .mem_wdat      ( d_mem_wdat      ), // [O][N] Memory Write Data
        .mem_rena      ( d_mem_rena      ), // [O][1] Memory Read Enable
        .mem_rdat      ( d_mem_rdat      ));// [I][N] Memory Read Data               

    APBMemoryInterface
    #(  //----------------------------------//-------------------------------------------
        // Parameter(s)                     // Description(s)
        //----------------------------------//-------------------------------------------
        .N             ( N               ), // Width of Data bus in bits.
        .D             ( D               ), // Depth of memory
        .B             ( 4               ), // Number of byte lanes.
        .O             ( 4               ), // Width of Slave Select bus in bits.
        .I             ( 1               )) // ID of Slave for select line.
    u_InstructionMemory                     //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Global Signals                   // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .pclk          ( clk             ), // [I][1] Clock
        .presetn       ( rstn            ), // [I][1] Reset (Active LOW)
        //----------------------------------//-------------------------------------------
        // Interface Signals                // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .paddr         ( i_HADDR         ), // [I][A] Address
        .pprot         ( i_HPROT         ), // [I][3] Protection type
        .pselx         ( i_HSEL          ), // [I][O] Select
        .penable       ( i_HTRANS        ), // [I][1] Enable
        .pwrite        ( i_HWRITE        ), // [I][1] Direction
        .pwdata        ( i_HWDATA        ), // [I][N] Write data
        .pstrb         ( 4'b1111         ), // [I][B] Write strobes
        .pready        ( i_HREADY        ), // [O][1] Ready
        .prdata        ( i_HRDATA        ), // [O][N] Read Data
        .pslverr       ( i_HSLVERR       ), // [O][1] Transfer failure
        //----------------------------------//-------------------------------------------
        // Memory Interface Signals         // Direction, Size & Description(s)
        //----------------------------------//-------------------------------------------
        .mem_wena      ( i_mem_wena      ), // [O][1] Memory Write Enable
        .mem_addr      ( i_mem_addr      ), // [O][A] Memory Address
        .mem_wdat      ( i_mem_wdat      ), // [O][N] Memory Write Data
        .mem_rena      ( i_mem_rena      ), // [O][1] Memory Read Enable
        .mem_rdat      ( i_mem_rdat      ));// [I][N] Memory Read Data               

    BRAM_TDP_MACRO 
    #(  //----------------------------------//-------------------------------------------
        // Parameter(s)                     // Description(s)
        //----------------------------------//-------------------------------------------
        .BRAM_SIZE     ( "36Kb"          ), // Target BRAM: "18Kb" or "36Kb"
        .DEVICE        ( "7SERIES"       ), // Target Device: "7SERIES" or "ULTRASCALE"
        .WRITE_MODE_A  ( "WRITE_FIRST"   ), // Port A Write Mode: "WRITE_FIRST", "READ_FIRST", or "NO_CHANGE"
        .WRITE_MODE_B  ( "WRITE_FIRST"   ), // Port B Write Mode: "WRITE_FIRST", "READ_FIRST", or "NO_CHANGE"
        .INIT_FILE     ( "sw/program.hex"), // Optional RAM Initialization File
        .SRVAL_A       ( 36'h000000000   ), // Set/Reset Value for Port A
        .SRVAL_B       ( 36'h000000000   ), // Set/Reset Value for Port B
        .READ_WIDTH_A  ( 32              ), // Valid values are 1-36 (19-36 only valid when BRAM_SIZE="36Kb")
        .READ_WIDTH_B  ( 32              ), // Valid values are 1-36 (19-36 only valid when BRAM_SIZE="36Kb")
        .WRITE_WIDTH_A ( 32              ), // Valid values are 1-36 (19-36 only valid when BRAM_SIZE="36Kb")
        .WRITE_WIDTH_B ( 32              )) // Valid values are 1-36 (19-36 only valid when BRAM_SIZE="36Kb")        
    u_BRAM_TDP_MACRO                        //-------------------------------------------- 
    (   //----------------------------------//--------------------------------------------
        // Memory Port A (Instruction)      // Direction, Size & Description(s)
        //----------------------------------//--------------------------------------------
        .CLKA          ( clk             ), // [I][1] Clock
        .RSTA          (~rstn            ), // [I][1] Reset (Active HIGH)
        .ADDRA         ( i_mem_addr[12:2]), // [I][A] Address
        .REGCEA        ( 1'b0            ), // [I][1] Output Register Enable
        .ENA           ( 1'b1            ), // [I][1] Enable
        .WEA           ( {4{i_mem_wena}} ), // [I][1] Write Enable
        .DIA           ( i_mem_wdat      ), // [I][N] Data Input
        .DOA           ( i_mem_rdat      ), // [O][D] Data Output
        //----------------------------------//--------------------------------------------
        // Memory Port B (Data)             // Direction, Size & Description(s)
        //----------------------------------//--------------------------------------------
        .CLKB          ( clk             ), // [I][1] Clock
        .RSTB          (~rstn            ), // [I][1] Reset (Active HIGH)
        .ADDRB         ( d_mem_addr[12:2]), // [I][A] Address
        .REGCEB        ( 1'b0            ), // [I][1] Output Register Enable
        .ENB           ( 1'b1            ), // [I][1] Enable
        .WEB           ( {4{d_mem_wena}} ), // [I][1] Write Enable
        .DIB           ( d_mem_wdat      ), // [I][N] Data Input        
        .DOB           ( d_mem_rdat      ));// [O][D] Data Output

    //-----------------------------------------------------------------------------------
    // Testbench Stimulus
    //-----------------------------------------------------------------------------------
    initial forever #5 clk = ~clk;

    initial begin
        rstn = 1'b0;
        repeat(20) @(posedge clk);
        rstn = 1'b1;
    end

    initial begin : STIMULUS
        // VCD Dumping                      //---------------------------------
        $dumpfile("MIPS32_1.vcd");          // VCD file name
        $dumpvars(0, MIPS32_1_tb);          // Dump all variables in MIPS32_1_tb
        $dumpon;                            // Turn on dumping
        // Initial Signals                  //---------------------------------
        clk = 1'b1;                         // Clock Signal
        rstn = 1'b0;                        // Reset Signal


        repeat(1000) @(posedge clk);
        $finish;
    end : STIMULUS


endmodule : MIPS32_1_tb

