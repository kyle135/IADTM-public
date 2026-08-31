//---------------------------------------------------------------------------------------
// File Name: tg16_line_buffer.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Double-Buffered Scanline Store
//
// Decouples the raster/compose engine from VGA scanout even though both run
// on the same pixel clock (the compose engine must finish next scanline's
// data during this scanline's time, so it needs to write a different bank
// than the one currently being scanned out). i_new_line (the hsync strobe)
// swaps which bank is being written; the read side always reads the other
// (completed) bank. Built on true_dual_port_memory, the same technology-
// abstracted dual-port primitive used elsewhere in this unit (e.g. the VCE
// palette RAM), so this carries no FPGA/ASIC-specific assumptions. Both
// ports share one clock here, so there is no cross-clock-domain concern.
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_line_buffer
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter integer WIDTH  = 320,         // Columns per Scanline
    parameter integer DATA_W = 9            // Composed Pixel Width
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire                     i_clk,      // Pixel Clock (Shared by Compose and Scanout)
    input  wire                     i_rst_n,     // Asynchronous Reset (Active Low)
    //--------------------------------------//-------------------------------------------
    // Write Side (Compose Engine)          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire                     i_new_line, // HSync Strobe: Swap the Write Bank
    input  wire [$clog2(WIDTH)-1:0] i_wadr,     // Column Being Written
    input  wire [DATA_W-1:0]        i_wdat,     // Composed Pixel Value
    input  wire                     i_we,       // Write Enable
    //--------------------------------------//-------------------------------------------
    // Read Side (VGA Scanout)              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [$clog2(WIDTH)-1:0] i_radr,     // Column Being Scanned Out
    output wire [DATA_W-1:0]        o_rdat      // Composed Pixel Value (1-Cycle Latency)
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    localparam integer COL_W = $clog2(WIDTH);

    logic r_wbank;                          // Bank Currently Being Written
    wire  w_read_bank;                       // Bank Currently Safe to Read (Completed)

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n)
            r_wbank <= 1'b0;
        else if (i_new_line)
            r_wbank <= ~r_wbank;
    end

    assign w_read_bank = ~r_wbank;

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .D          ( DATA_W            ), // Data Width
        .N          ( WIDTH * 2         ), // Number of Entries (2 Banks)
        .A          ( COL_W + 1         ), // Address Width (+1 for Bank Select)
        .REGISTERED ( 1'b1              )) // Registered Output
    u_banks                                //-------------------------------------------
    (   //---------------------------------//-------------------------------------------
        // Port A: Write (Compose Engine)  // Size & Descriptions
        //---------------------------------//-------------------------------------------
        .i_aclk     ( i_clk             ), // [ 1] Clock
        .i_arst_n    ( i_rst_n            ), // [ 1] Asynchronous Reset (Active Low)
        .i_aadr     ( {r_wbank, i_wadr} ), // [A] Address
        .i_aena     ( 1'b1              ), // [ 1] Enable
        .i_awena    ( i_we              ), // [ 1] Write Enable
        .i_awstrb   ( 2'b01             ), // [ 2] Write Strobe
        .i_awdat    ( i_wdat            ), // [D] Write Data
        .o_ardat    (                   ), // [D] Read Data (Unused)
        //---------------------------------//--------------------------------------------
        // Port B: Read (VGA Scanout)      // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_bclk     ( i_clk             ), // [ 1] Clock
        .i_brst_n    ( i_rst_n            ), // [ 1] Asynchronous Reset (Active Low)
        .i_badr     ( {w_read_bank, i_radr} ), // [A] Address
        .i_bena     ( 1'b1              ), // [ 1] Enable
        .i_bwena    ( 1'b0              ), // [ 1] Write Enable (Read-Only Port)
        .i_bwstrb   ( 2'b00             ), // [ 2] Write Strobe
        .i_bwdat    ( {DATA_W{1'b0}}    ), // [D] Write Data (Unused)
        .o_brdat    ( o_rdat            ));// [D] Read Data

endmodule : tg16_line_buffer
`default_nettype wire
