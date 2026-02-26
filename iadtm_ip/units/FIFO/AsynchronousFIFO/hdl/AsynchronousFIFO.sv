//---------------------------------------------------------------------------------------
// Copyright:
// Company:     It's All Digital To Me Corp
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Asynchronous FIFO
//---------------------------------------------------------------------------------------
`default_nettype none
module AsynchronousFIFO
#(  //----------------------------------//-------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-------------------------------------
    parameter int       D = 32,         // Data bus width in bits
    parameter int       N = 1024,       // Number of elements (must be power of 2)
    parameter int       A = $clog2(N),  // Address bus width in bits
    parameter int       P = A + 1       // Pointer bus width in bits
)  (//----------------------------------//-------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//-------------------------------------
    input  wire         wclk,           // Write Clock
    input  wire         wrstn,          // Write reset (Active-Low)
    input  wire         wena,           // Write enable
    input  wire [D-1:0] wdat,           // Write data
    output wire         full,           // FIFO is full
    //----------------------------------//-------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//-------------------------------------
    input  wire         rclk,           // Read clock
    input  wire         rrstn,          // Read reset (Active-Low)
    input  wire         rena,           // Read enable
    output wire [D-1:0] rdat,           // Read data
    output wire         empty           // FIFO is emtpy
);

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    wire [P-1:0] grptr, drptr;
    wire [P-1:0] gwptr, dwptr;
    wire [P-1:0] wclk_grptr, wclk_drptr;
    wire [P-1:0] rclk_gwptr, rclk_dwptr;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign full  = (dwptr[A-1:0]      == wclk_drptr[A-1:0]) & (dwptr[A] ^ wclk_drptr[A]);
    assign empty = (rclk_dwptr[P-1:0] == drptr[P-1:0]);

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    //               Counter       GrayPointerEncode  TwoStageSynchronizer
    //            .----------.       .-----------.      .----------.
    //            |          |       |           |      |          |
    // wena  ---->| inc  cnt |------>| dptr gptr |----->| din dout |-----> rclk_wptr
    // wrstn ---->| rstn     |       |           |      |          |
    // wclk  ---->|>         |     .-|>          |    .-|>         |
    //          | '----------'     | '-----------'    | '----------'
    //           '-----------------'                  |
    // rclk  -----------------------------------------'
    Counter
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------    
        .C              ( P              )) // Width of counter bus in bits
    u_Counter_dwptr                         //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Inputs                           // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .clk            ( wclk           ), // [I][1] Write clock
        .rstn           ( wrstn          ), // [I][1] Write reset (Active-Low)
        .inc            ( wena           ), // [I][1] Increment pointer
        //----------------------------------//-------------------------------------------
        // Outputs                          // Direction, Size & Descriptionss
        //----------------------------------//-------------------------------------------
        .cnt            ( dwptr          ));// [O][C] Counter

    GrayCodeEncode
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .P              ( P              )) // Pointer bus width in bits
    GrayCodeEncode_wptr                     //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Inputs                           // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .dptr           ( dwptr          ), // [I][P] Gray coded pointer
        //----------------------------------//-------------------------------------------
        // Outputs                          // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .gptr           ( gwptr         )); // [O][P] Binary coded decimal pointer

    TwoStageSynchronizer
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .N              ( P             ))  // Data bus width in bits
    u_TwoStageSynchronizer_gwptr
    (   //----------------------------------//-------------------------------------------
        // Data to be synchronized          // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .sdat           ( gwptr          ), // [I][N] Source data to be synchronized
        //----------------------------------//-------------------------------------------
        // Synchronized data                // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .dclk           ( rclk           ), // [I][1] Clock to synchronize data to
        .ddat           ( rclk_gwptr     ));// [O][N] Synchronized data

    GrayCodeDecode
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .P              ( P              )) // Pointer bus width in bits
    GrayCodeDecode_rclk_dwptr               //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Inputs                           // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .gptr           ( rclk_gwptr      ), // [I][P] Gray coded pointer
        //----------------------------------//-------------------------------------------
        // Outputs                          // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .dptr           ( rclk_dwptr    )); // [O][P] Binary coded decimal pointer

    //               Counter       GrayPointerEncode  TwoStageSynchronizer
    //            .----------.       .-----------.      .----------.
    //            |          |       |           |      |          |
    // rena  ---->| inc  cnt |------>| dptr gptr |----->| din dout |-----> wclk_rptr
    // rrstn ---->| rstn     |       |           |      |          |
    // rclk  ---->|>         |     .-|>          |    .-|>         |
    //          | '----------'     | '-----------'    | '----------'
    //           '-----------------'                  |
    // wclk  -----------------------------------------'
    Counter
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------    
        .C              ( P              )) // Width of counter bus in bits
    u_Counter_rwptr                         //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Inputs                           // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .clk            ( rclk           ), // [I][1] Write clock
        .rstn           ( rrstn          ), // [I][1] Write reset (Active-Low)
        .inc            ( rena           ), // [I][1] Increment pointer
        //----------------------------------//-------------------------------------------
        // Outputs                          // Direction, Size & Descriptionss
        //----------------------------------//-------------------------------------------
        .cnt            ( drptr          ));// [O][C] Counter

    GrayCodeEncode
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .P              ( P              )) // Pointer bus width in bits
    GrayCodeEncode_rptr                     //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Inputs                           // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .dptr           ( drptr          ), // [I][P] Gray coded pointer
        //----------------------------------//-------------------------------------------
        // Outputs                          // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .gptr           ( grptr         )); // [O][P] Binary coded decimal pointer

    TwoStageSynchronizer
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .N              ( P             ))  // Data bus width in bits
    u_TwoStageSynchronizer_grptr
    (   //----------------------------------//-------------------------------------------
        // Data to be synchronized          // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .sdat           ( grptr          ), // [I][N] Source data to be synchronized
        //----------------------------------//-------------------------------------------
        // Synchronized data                // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .dclk           ( wclk           ), // [I][1] Clock to synchronize data to
        .ddat           ( wclk_grptr     ));// [O][N] Synchronized data

    GrayCodeDecode
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .P              ( P              )) // Pointer bus width in bits
    GrayCodeDecode_wclk_rptr                //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Inputs                           // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .gptr           ( wclk_grptr      ), // [I][P] Gray coded pointer
        //----------------------------------//-------------------------------------------
        // Outputs                          // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .dptr           ( wclk_drptr    )); // [O][P] Binary coded decimal pointer        

    SimpleDualPortMemory
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .D              ( D              ), // Data bus width in bits    
        .N              ( N              ), // Number of elements in memory (depth)
        
        .A              ( A              )) // Addres bus width in bits
    u_SimpleDualPortMemory                  //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Write Interface                  // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .wclk           ( wclk           ), // [I][1] Write clock
        .wadr           ( dwptr[A-1:0]   ), // [I][A] Write address bus
        .wena           ( wena           ), // [I][1] Write enable
        .wdat           ( wdat           ), // [I][D] Write data bus
        //----------------------------------//-------------------------------------------
        //  Read Interface                  // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .rclk           ( rclk           ), // [I][1] Read clock
        .radr           ( drptr[A-1:0]   ), // [I][A] Read address bus
        .rena           ( rena           ), // [I][1] Read enable
        .rdat           ( rdat           ));// [O][D] Read data bus

endmodule : AsynchronousFIFO
`default_nettype wire
