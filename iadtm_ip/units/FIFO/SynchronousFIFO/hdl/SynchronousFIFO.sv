

`default_nettype none
module SynchronousFIFO
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int       D = 64,             // Data bus width in bits
    parameter int       N = 8192,           // FIFO depth in words (must be a power of 2)
    parameter int       A = $clog2(N)       // Address width, calculated from FIFO depth
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         clk,                // Core clock
    input  wire         rstn,               // Active low reset
    //--------------------------------------//-------------------------------------------
    // FIFO Write Interface                 // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [D-1:0] fifo_wdata,         // FIFO write data 
    input  wire         fifo_wena,          // FIFO write enable
    output wire         fifo_full,          // FIFO full signal
    //--------------------------------------//-------------------------------------------
    // FIFO Read Interface                  // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [D-1:0] fifo_rdata,         // FIFO read data    
    input  wire         fifo_rena,          // FIFO read enable
    output wire         fifo_empty          // FIFO empty signal
);

    //-----------------------------------------------------------------------------------
    // Local Parameters   
    //-----------------------------------------------------------------------------------
    localparam int P = A + 1;                // Pointer width, one more than address width


    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    wire [P-1:0] rptr; 
    wire [P-1:0] wptr;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign fifo_full  = (wptr[A-1:0] == rptr[A-1:0]) & (wptr[A] ^ rptr[A]) & ~(fifo_wena & fifo_rena);
    assign fifo_empty = (wptr[P-1:0] == rptr[P-1:0]) & ~(fifo_wena & fifo_rena);

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------


    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
    Counter
    #(  //---------------------------------------//--------------------------------------
        // Parameters                            // Descriptions
        //---------------------------------------//--------------------------------------
        .C       ( P                          )) // Width of counter bus in bits
    u_Counter_dwptr                              //--------------------------------------
    (   //---------------------------------------//--------------------------------------
        // Inputs                                // Direction, Size & Descriptions
        //---------------------------------------//--------------------------------------
        .clk     ( clk                        ), // [I][1] Write clock
        .rstn    ( rstn                       ), // [I][1] Write reset (Active-Low)
        .inc     ( fifo_wena                  ), // [I][1] Increment pointer
        //---------------------------------------//--------------------------------------
        // Outputs                               // Direction, Size & Descriptionss
        //---------------------------------------//--------------------------------------
        .cnt     ( wptr                       ));// [O][C] Counter

    Counter
    #(  //---------------------------------------//--------------------------------------
        // Parameters                            // Descriptions
        //---------------------------------------//--------------------------------------
        .C       ( P                          )) // Width of counter bus in bits
    u_Counter_rwptr                              //----------------------------------------
    (  //----------------------------------------//--------------------------------------
        // Inputs                                // Direction, Size & Descriptions
        //---------------------------------------//--------------------------------------
        .clk     ( clk                        ), // [I][1] Write clock
        .rstn    ( rstn                       ), // [I][1] Write reset (Active-Low)
        .inc     ( fifo_rena                  ), // [I][1] Increment pointer
        //---------------------------------------//--------------------------------------
        // Outputs                               // Direction, Size & Descriptionss
        //---------------------------------------//--------------------------------------
        .cnt     ( rptr                       ));// [O][C] Counter

    SimpleDualPortMemory
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .D              ( D              ), // Data bus width in bits
        .N              ( N              ), // Number of elements in memory (depth)
        .A              ( A              )) // Address bus width in bits
    u_SimpleDualPortMemory                  //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Global Signals                  // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .clk            ( clk            ), // [I][1] Core clock
        .rstn           ( rstn           ), // [I][1] Core reset (active-low)
        //----------------------------------//-------------------------------------------
        // Write Interface                  // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .wadr           ( wptr[A-1:0]    ), // [I][A] Write address bus
        .wena           ( fifo_wena      ), // [I][1] Write enable
        .wdat           ( fifo_wdata     ), // [I][N] Write data bus
        //----------------------------------//-------------------------------------------
        //  Read Interface                  // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .radr           ( rptr[A-1:0]    ), // [I][A] Read address bus
        .rena           ( fifo_rena      ), // [I][1] Read enable
        .rdat           ( fifo_rdata     ));// [O][N] Read data bus

endmodule : SynchronousFIFO
`default_nettype wire