// Author: Kyle D. Gilsdorf


`default_nettype none
module symbol_interface
#(  //---------------------------------------------//----------------------------------------------
    // Parameters                                  // Descriptions
    //---------------------------------------------//----------------------------------------------
    parameter integer       G_CpC  = 37,           // 
    parameter integer       G_CpCW = $clog2(G_CpC) //
)  (//---------------------------------------------//----------------------------------------------
    // AXI-Stream Symbol Globals                   // Descriptions
    //---------------------------------------------//----------------------------------------------
    input  wire             axis_sym_clk,          // AXI-Stream Symbol clock
    input  wire             axis_sym_rst,          // AXI-Stream Symbol Reset (Active-High)
    //---------------------------------------------//----------------------------------------------
    // AXI-Stream Symbol Configuration             // Descriptions
    //---------------------------------------------//----------------------------------------------
    input  wire             tone_enable,           // Enable tne playback of tones (Carrier Wave no data)
    input  wire [      1:0] tone_select,           // Wnicn tone are we selecting for playback
    input  wire             tone_load,             // Clock wide pulse indicating valid pre-arm value is valid.
    input  wire             arm,                   // Transmit signal in space.
    // AXI-Stream In-Phase Code                    //----------------------------------------------
    input  wire             axis_sym_i_ena,        // AXI Stream I Symbol Enable
    output wire             axis_sym_i_ready,      // AXI-Stream target is ready to accept I Symbol
    input  wire             axis_sym_i_valid,      // AXI-Stream initiatior has valid data
    input  wire             axis_sym_i_sop,        // Positive Edge Detect of Arm and Ready
    input  wire             axis_sym_i_data,       // AXI-Stream I Symbol
    // AXI-Stream Quadrature Code                  //----------------------------------------------
    input  wire             axis_sym_q_ena,        // AXI Stream Q Symbol Enable
    output wire             axis_sym_q_ready,      // AXI-Stream target is ready to accept Q Symbol
    input  wire             axis_sym_q_valid,      // AXI-Stream Q has valid data
    input  wire             axis_sym_q_sop,        // Positive Edge Detect of Arm and Ready
    input  wire             axis_sym_q_strobe,     // AXI-Stream Q Symbol is valid
    input  wire             axis_sym_q_data,       // AXI-Stream Q Symbol
    //---------------------------------------------//----------------------------------------------
    // AXI-Stream SerDes Globals                   // Descriptions
    //---------------------------------------------//----------------------------------------------
    input  wire             axis_fc_clk,           // AXI-Stream Clock
    input  wire             axis_fc_rst,           // AXI-Stream Reset (Active-High)
    output wire             axis_fc_s_sop,         // AXI-Stream Start of Packet
    input  wire             axis_fc_s_ready,       // AXI-Stream Ready
    output wire             axis_fc_s_valid,       // AXI-Stream Valid
    output reg [       2:0] axis_fc_s_curr,        // AXI-Stream Current Data
    output reg [       2:0] axis_fc_s_next         // AXI-Stream Next Data
);

    //---------------------------------------------------------------------------------------------
    // Local Parameters
    //---------------------------------------------------------------------------------------------

    // Symbol/Waveform Mapings                     //----------------------------------------------
    localparam bit [2:0] PSIN = 3'b100;            // +SIN Test Tone
    localparam bit [2:0] NSIN = 3'b101;            // -SIN Test Tone
    localparam bit [2:0] PCOS = 3'b110;            // +COS Test Tone
    localparam bit [2:0] NCOS = 3'b111;            // -COS Test Tone
    localparam bit [2:0] PSIN_PCOS = 3'b011;       // +SIN +COS GPS Waveform
    localparam bit [2:0] NSIN_PCOS = 3'b001;       // -SIN +COS GPS Waveform
    localparam bit [2:0] PSIN_NCOS = 3'b010;       // +SIN -COS GPS Waveform
    localparam bit [2:0] NSIN_NCOS = 3'b000;       // -SIN -COS GPS Waveform
    localparam int SW  = 3;                        // Symbol Width
    localparam int SBW = 2*SW;                     // FIFO Width
    
    //---------------------------------------------------------------------------------------------
    // Local Nets
    //---------------------------------------------------------------------------------------------
    // Symbols                                     //----------------------------------------------
    reg               axis_fc_fifo_s_next_valid;   // AXI-Stream FIFO Next Valid
    reg               axis_fc_fifo_s_curr_valid;   // AXI-Stream FIFO Current Valid
    reg  [    SW-1:0] axis_fc_fifo_s_curr;         // AXI-Stream FIFO Current Data
    reg  [    SW-1:0] axis_fc_fifo_s_next;         // AXI-Stream FIFO Next Data
    reg               axis_sym_q_data_r;           // Q Symbol (registered)
    reg               tone_enable_r;               // Registered Tone Enable
    reg  [       1:0] tone_select_r;               // Registered Tone Select
    // FIFO Write Interface                        //----------------------------------------------
    reg  [       3:0] fifo_wdata_r;                // Data to be pushed into FIFO
    reg               fifo_wvalid_r;               // Write Enable
    reg  [       3:0] fifo_wdata;                  // Data to be pushed into FIFO
    reg               fifo_wvalid;                 // Write Enable
    wire              fifo_wvalid_c;               // Write Enable
    wire              fifo_full;                   // FIFO is full
    wire              fifo_almost_full;            // FIFO is almost full (Based on Watermark)
    wire              fifo_not_full;               // FIFO is full
    // FIFO Read Interface                         //----------------------------------------------
    reg               fifo_rvalid;                 // Read from FIFO
    wire [       3:0] fifo_rdata;                  // Data read from FIFO
    wire              fifo_empty;                  // FIFO is empty
    wire              fifo_not_empty;              // FIFO is not empty
    // AXI-Stream Buffer Inputs                    //----------------------------------------------
    wire              axis_fc_fifo_s_ready;        // AXI-Stream FIFO Ready
    reg               axis_fc_fifo_s_valid;        // AXI-Stream FIFO Valid
    reg               axis_fc_fifo_s_sop;          // AXI-Stream FIFO Start of Packet
    wire [   SBW-1:0] axis_fc_fifo_s_data;         // AXI-Stream FIFO Data
    // AXI-Stream Buffer Outputs                   //----------------------------------------------
    wire [   SBW-1:0] axis_fc_s_data;              // AXI-Stream Data
    wire [       6:0] axis_fc_s_data_w;            // AXI-Stream Data Width
    wire              axis_sym_sop;                // AXI-Stream Start of Packet
    // FIFO Controls
    reg               fifo_rrst, fifo_rrst_r1, fifo_rrst_r2;
    reg               fifo_wrst, fifo_wrst_r1, fifo_wrst_r2;

    //---------------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //---------------------------------------------------------------------------------------------
    assign fifo_not_full       = ~fifo_full;
    assign fifo_not_empty      = ~fifo_empty;
    assign axis_fc_s_sop       = axis_fc_s_data_w[6];
    assign axis_fc_fifo_s_data = {axis_fc_fifo_s_curr, axis_fc_fifo_s_next};
    assign axis_sym_sop        = axis_sym_q_sop | axis_sym_i_sop;
    assign axis_sym_i_ready    = arm & ~fifo_almost_full;
    assign axis_sym_q_ready    = arm & ~fifo_almost_full;
    assign fifo_wvalid_c       = arm & (axis_sym_q_valid | axis_sym_i_valid) & ~fifo_almost_full;

    //---------------------------------------------------------------------------------------------
    // Syncnronous Logic
    //---------------------------------------------------------------------------------------------
    always @* begin
        axis_fc_s_curr = axis_fc_s_data_w[5:3];
        axis_fc_s_next = axis_fc_s_data_w[2:0];
    end

    // Flopping to reduce combinational/routing delay for modulated output in tne next syncnronous block
    always_ff @(posedge axis_sym_clk, posedge axis_sym_rst) begin
        if (axis_sym_rst) begin
            tone_enable_r <= 1'b0;
            tone_select_r <= 2'd0;
        end
        else if (tone_load) begin
            tone_enable_r <= tone_enable;
            tone_select_r <= tone_select;
        end
    end

    //---------------------------------------------------------------------------------------------
    // L1 AXI-Stream to Asynchronous FIFO
    // We       
    //              Tone Enable
    //  ------------------------------------------.
    //                                            |
    //  .------------------------. I Symbol   |\  |
    //  | P   BaseBand Modulator | ---------> | \ |-----.
    //  '------------------------'            |  \|     |
    //  .------------------------. Q Symbol   |   \     |
    //  | C/A BaseBand Modulator | ---------> |    \    |                Asyncnronous FIFO
    //  '------------------------'            |     \   |        .---------------------------------
    //                                        |      |  |  3     | .-.-.-.-.-.-.-.-.      .-.-.-.-.
    //                                        |      |--+--/---->| | | | | | | | | | .....| | | | |
    //  .------------------------. I Symbol   |      |           | | | | | | | | | | .....| | | | |
    //  |    Tone Select [0]     | ---------> |     /            | '-'-'-'-'-'-'-'-'      '-'-'-'-'
    //  '------------------------'            |    /             '---------------------------------
    //  .------------------------. Q Symbol   |   /
    //  |    Tone Select [!]     | ---------> |  /
    //  '------------------------'            | /
    //                                        |/

    always @(posedge axis_sym_clk, posedge axis_sym_rst) begin
        if (axis_sym_rst) begin
            // P Interface
            axis_sym_q_data_r     <= 1'b0;
            // FIFO Interface
            fifo_wvalid_r         <= 1'b0;
            fifo_wdata_r          <= 4'd0;
        end
        // We are transmitting tones. We assert ready even though
        // we aren't pulling from the I or Q AXI-Stream.
        else if (arm & ~fifo_almost_full &  tone_enable_r) begin
            fifo_wvalid_r         <= 1'b1;
            fifo_wdata_r          <= {axis_sym_sop, 1'b1, tone_select_r};
        end
        // If we are not transmitting tones, we check to see if there
        // is room in the FIFO's.
        else if (arm &  ~fifo_almost_full & ~tone_enable_r & ~axis_sym_q_sop & ~axis_sym_i_sop) begin
            // If there is a Q symbol (1/10'the the frequency of I Symbols) we 
            // capture this Q for use against the next 9 I's after this one.
            if      (axis_sym_i_valid &  axis_sym_q_valid & axis_sym_q_strobe) begin
                axis_sym_q_data_r   <= axis_sym_q_data;
                fifo_wvalid_r       <= 1'b1;
                // Symbol/Waveform Mapings
                // PSIN      100      // +SIN Test Tone
                if      ( axis_sym_i_ena & ~axis_sym_q_ena &  axis_sym_i_data  ) fifo_wdata_r <= {1'b0, PSIN};
                // NSIN      101      // -SIN Test Tone
                else if ( axis_sym_i_ena & ~axis_sym_q_ena & ~axis_sym_i_data  ) fifo_wdata_r <= {1'b0, NSIN};
                // PCOS      110      // +COS Test Tone
                else if (~axis_sym_i_ena &  axis_sym_q_ena &  axis_sym_q_data  ) fifo_wdata_r <= {1'b0, PCOS};
                // NCOS      111      // -COS Test Tone
                else if (~axis_sym_i_ena &  axis_sym_q_ena & ~axis_sym_q_data  ) fifo_wdata_r <= {1'b0, NCOS}; 
                // PSIN_PCOS 011      // +SIN +COS GPS Waveform
                // NSIN_PCOS 001      // -SIN +COS GPS Waveform
                // PSIN_NCOS 010      // +SIN -COS GPS Waveform
                // NSIN_NCOS 000      // -SIN -COS GPS Waveform
                else                                                             fifo_wdata_r <= {1'b0, 1'b0, axis_sym_i_data, axis_sym_q_data  };
            end
            // If this is the other 9 I's Symbols or if we don't have a Q this 
            // pushes the regstered Q Symbol (0 if no C/A) and the current Q.
            else if (axis_sym_i_valid & ~axis_sym_q_valid) begin
                fifo_wvalid_r       <= 1'b1;
                // Symbol/Waveform Mapings
                // PSIN      100      // +SIN Test Tone
                if      ( axis_sym_i_ena & ~axis_sym_q_ena &  axis_sym_i_data  ) fifo_wdata_r <= {1'b0, PSIN};
                // NSIN      101      // -SIN Test Tone
                else if ( axis_sym_i_ena & ~axis_sym_q_ena & ~axis_sym_i_data  ) fifo_wdata_r <= {1'b0, NSIN};
                // PCOS      110      // +COS Test Tone
                else if (~axis_sym_i_ena &  axis_sym_q_ena &  axis_sym_q_data_r) fifo_wdata_r <= {1'b0, PCOS};
                // NCOS      111      // -COS Test Tone              
                else if (~axis_sym_i_ena &  axis_sym_q_ena & ~axis_sym_q_data_r) fifo_wdata_r <= {1'b0, NCOS};
                // PSIN_PCOS 011      // +SIN +COS GPS Waveform
                // NSIN_PCOS 001      // -SIN +COS GPS Waveform
                // PSIN_NCOS 010      // +SIN -COS GPS Waveform
                // NSIN_NCOS 000      // -SIN -COS GPS Waveform
                else                                                             fifo_wdata_r <= {1'b0, 1'b0, axis_sym_i_data,  axis_sym_q_data_r};
            end
            else begin
                fifo_wvalid_r       <= 1'b0;
            end
        end
        else begin
            // FIFO Interface
            fifo_wvalid_r           <= 1'b0;
        end
    end

    always @(posedge axis_sym_clk, posedge axis_sym_rst)
        if (axis_sym_rst) begin
            fifo_wdata  <= 6'd0;
            fifo_wvalid <= 1'd0;
        end
        else begin
            fifo_wdata  <= fifo_wdata_r;
            fifo_wvalid <= fifo_wvalid_r;
        end

    always @(posedge axis_sym_clk, posedge axis_sym_rst)
        if (axis_sym_rst) begin
            fifo_wrst_r2 <= 1'b1;
            fifo_wrst_r1 <= 1'b1;
            fifo_wrst    <= 1'b1;
        end
        else begin
            fifo_wrst_r2 <= ~arm;
            fifo_wrst_r1 <= fifo_wrst_r2;
            fifo_wrst    <= fifo_wrst_r1;
        end

    //---------------------------------------------------------------------------------------------
    // Symbol to Waveform Mapping
    //                                                          |\
    //                                               11         | \
    //                   psin_pcos_axis_tx_data --------------->|  \
    //                                               10         |   \        
    //                   psin_ncos_axis_tx_data --------------->| M  |
    //                                               00         | U  |--> axis_waveform_data
    //                   nsin_ncos_axis_tx_data --------------->| X  |
    //                                               01         |   /   
    //                   nsin_pcos_axis_tx_data --------------->|  /
    //                                                          | /|
    //                                                          |/ |
    // ----------------.                         .-----------------+ 
    //       .-.-.-.-. | I/Q Symbols  .------.   '    .------.     |
    //  .....| | | | | |--------------| D  Q |---'----| D  Q |-----'
    //  .....| | | | | |              |>     |        |>     |      
    //       '-'-'-'-' |              '------'        '------'
    // ----------------'             axis_fc_s_next     axis_fc_s_curr
    //
    always_ff @(posedge axis_fc_clk, posedge axis_fc_rst)
        if (axis_fc_rst) begin
            // AXI-Stream Frame Clock Symbol Interface
            axis_fc_fifo_s_valid          <= 1'b0;
            axis_fc_fifo_s_sop            <= 1'b0;
            axis_fc_fifo_s_curr_valid     <= 1'b0;
            axis_fc_fifo_s_curr           <= 3'b000;
            axis_fc_fifo_s_next_valid     <= 1'b0;
            axis_fc_fifo_s_next           <= 3'b000;
            // FIFO Read Interface
            fifo_rvalid                   <= 1'b0;
        end
        // [Get the First Chip]
        // So, if we are just starting out we can only know the current symbol.
        // We get that before even starting to transmiter
        else if (arm & axis_fc_s_ready & ~fifo_empty & ~axis_fc_fifo_s_curr_valid & ~axis_fc_fifo_s_next_valid) begin
            axis_fc_fifo_s_curr_valid     <= 1'b1;
            axis_fc_fifo_s_curr           <= fifo_rdata[2:0];        
            // FIFO Read Interface
            fifo_rvalid                   <= 1'b1;
        end
        else if (arm & axis_fc_s_ready & ~fifo_empty &  axis_fc_fifo_s_curr_valid & ~axis_fc_fifo_s_next_valid) begin
            // AXI-Stream Frame Clock Symbol Interface
            axis_fc_fifo_s_valid          <= 1'b1;
            axis_fc_fifo_s_sop            <= 1'b0;
            if (~axis_fc_fifo_s_next_valid) begin
                axis_fc_fifo_s_next_valid <= 1'b1;
                axis_fc_fifo_s_next       <= fifo_rdata[2:0];
            end
            // FIFO Read Interface
            fifo_rvalid                   <= 1'b0;
        end
        // So, if we are at the end of the the chip we need to have the current we need to able to get the next chip.
        else if (arm & axis_fc_s_ready & ~fifo_empty &  axis_fc_fifo_s_curr_valid &  axis_fc_fifo_s_next_valid) begin 
            // AXI-Stream Frame Clock Symbol Interface
            axis_fc_fifo_s_valid          <= 1'b1;
            axis_fc_fifo_s_sop            <= 1'b0;
            // Switch over to the next symbol.
            axis_fc_fifo_s_curr           <= axis_fc_fifo_s_next;
            axis_fc_fifo_s_next           <= fifo_rdata[2:0];
            // FIFO Read Interface
            fifo_rvalid                   <= 1'b1;
        end 
        else begin
            // AXI-Stream Frame Clock Symbol Interface
            axis_fc_fifo_s_valid          <= 1'b0;
            axis_fc_fifo_s_sop            <= 1'b0;
            // FIFO Read Interface
            fifo_rvalid                   <= 1'b0;
        end
    
        always_ff @(posedge axis_fc_clk, posedge axis_fc_rst)
        if (axis_fc_rst) begin
            fifo_rrst_r2 <= 1'b1;
            fifo_rrst_r1 <= 1'b1;
            fifo_rrst    <= 1'b1;
        end
        else begin
            fifo_rrst_r2 <= ~arm & ~fifo_empty;
            fifo_rrst_r1 <= fifo_rrst_r2;
            fifo_rrst    <= fifo_rrst_r1;
        end

    //---------------------------------------------------------------------------------------------
    // Module Instantiation
    //   The legacy external `AsynchronousFIFO` IP was replaced with the in-tree
    //   `fifo_asynchronous` core: parameters W/D map to D/N, resets are inverted
    //   from active-HIGH to active-LOW, and overflow/underflow (which the legacy
    //   IP declared "statically set") are dropped since dds had no consumer for
    //   them. Watermarks WL/RL are forwarded directly.
    //---------------------------------------------------------------------------------------------
    fifo_asynchronous
    #(  //---------------------------------------//------------------------------------------------
        // Parameters                            // Descriptions
        //---------------------------------------//------------------------------------------------
        .D             ( 4                    ), // Data width in bits
        .N             ( 128                  ), // Depth of FIFO (must be power of 2)
        .WL            ( 120                  ), // Watermark for almost full
        .RL            ( 8                    )) // Watermark for almost empty
    u_fifo_asynchronous                          //
    (   //---------------------------------------//------------------------------------------------
        // Write interface (wclk domain)         // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .i_wclk        ( axis_sym_clk         ), // [I][1] Core Clock
        .i_wrst_n      ( ~fifo_wrst           ), // [I][1] Inverted: dds drives active-HIGH
        .i_wena        ( fifo_wvalid          ), // [I][1] Write Enable
        .i_wdat        ( fifo_wdata           ), // [I][W] Data to be pushed into FIFO
        .o_full        ( fifo_full            ), // [O][1] FIFO is full
        .o_almost_full ( fifo_almost_full     ), // [O][1] FIFO is almost full (Based on Watermark)
        //---------------------------------------//------------------------------------------------
        // Read interface (rclk domain)          // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .i_rclk        ( axis_fc_clk          ), // [I][1] Core Clock
        .i_rrst_n      ( ~fifo_rrst           ), // [I][1] Inverted: dds drives active-HIGH
        .i_rena        ( fifo_rvalid          ), // [I][1] Read from FIFO
        .o_rdat        ( fifo_rdata           ), // [O][W] Data read from FIFO
        .o_empty       ( fifo_empty           ), // [O][1] FIFO is empty
        .o_almost_empty(                      ));// [O][1] Unused

    // The legacy external `axis_register` IP (with REG_TYPE=2 skid buffer)
    // was replaced with the in-tree `axis_buffer`: parameter DATA_WIDTH maps
    // to D, the reset is inverted from active-HIGH (dds convention) to
    // active-LOW (`axis_rst_n`), and the s_axis_t*/m_axis_t* ports map onto
    // axis_buffer's axis_in_*/axis_out_* names. axis_buffer is itself a
    // 1-deep skid register slice, which matches the REG_TYPE=2 behaviour.
    axis_buffer
    #(  //---------------------------------------//------------------------------------------------
        // Parameters                            // Descriptions
        //---------------------------------------//------------------------------------------------
        .D             ( 7                    )) // Width of AXI stream interfaces in bits
    u_axis_buffer
    (   //---------------------------------------//------------------------------------------------
        // Global Inputs                         // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .axis_clk      ( axis_fc_clk          ), // [I][1] AXI-Stream JESD Frame Clock
        .axis_rst_n     ( ~axis_fc_rst         ), // [I][1] Inverted: dds drives active-HIGH
        //---------------------------------------//------------------------------------------------
        // AXI Stream input                      // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .axis_in_ready ( axis_fc_fifo_s_ready ), // [O][1] AXI Stream Ready
        .axis_in_valid ( axis_fc_fifo_s_valid ), // [I][1] AXI Stream Valid
        .axis_in_data  ({axis_fc_fifo_s_sop,     // [I][1] AXI Stream Start of Packet
                         axis_fc_fifo_s_next,    // [I][3] AXI Stream Next Symbol
                         axis_fc_fifo_s_curr} ), // [I][3] AXI Stream Current Symbol
        //---------------------------------------//------------------------------------------------
        // AXI Stream output                     // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .axis_out_ready( axis_fc_s_ready      ), // [I][1] AXI Stream Ready
        .axis_out_valid( axis_fc_s_valid      ), // [O][1] AXI Stream Valid
        .axis_out_data ( axis_fc_s_data_w     ));// [O][7] AXI Stream Data

endmodule : symbol_interface
`default_nettype wire
