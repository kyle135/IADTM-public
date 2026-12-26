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
    output reg              axis_fc_s_sop,         // axis_fc_s_next is the first symbol of a packet
    input  wire             axis_fc_s_ready,       // Chip boundary: the wave mux moves to axis_fc_s_next
    output reg              axis_fc_s_valid,       // axis_fc_s_next is a symbol that has not been played
    output reg [       2:0] axis_fc_s_curr,        // Symbol being played, two clocks after its boundary
    output reg [       2:0] axis_fc_s_next         // Symbol after the boundary (the same one if none waits)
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
    
    //---------------------------------------------------------------------------------------------
    // Local Nets
    //---------------------------------------------------------------------------------------------
    // Symbols                                     //----------------------------------------------
    reg               axis_sym_q_data_r;           // Q Symbol (registered)
    reg               axis_sym_sop_r;              // Marker seen without a symbol: goes with the next one
    wire              axis_sym_sop;                // The symbol accepted now is the first of a packet
    wire              axis_sym_q_new;              // A new Q Symbol arrives
    wire              axis_sym_q_now;              // Q Symbol for the I Symbol accepted now
    wire              axis_sym_ready;              // Symbols are accepted
    reg  [       2:0] symbol_c;                    // Waveform code of the symbol accepted now
    reg  [       2:0] symbol_curr;                 // Symbol being played
    reg               playing;                     // The first symbol has started
    reg               tone_enable_r;               // Registered Tone Enable
    reg  [       1:0] tone_select_r;               // Registered Tone Select
    // FIFO Write Interface                        //----------------------------------------------
    reg  [       3:0] fifo_wdata_r;                // Data to be pushed into FIFO
    reg               fifo_wvalid_r;               // Write Enable
    reg  [       3:0] fifo_wdata;                  // Data to be pushed into FIFO
    reg               fifo_wvalid;                 // Write Enable
    wire              fifo_almost_full;            // FIFO is almost full (Based on Watermark)
    // FIFO Read Interface                         //----------------------------------------------
    wire              fifo_rena;                   // Read from FIFO
    reg               fifo_rvalid;                 // fifo_rdata is the word read in the previous clock
    wire [       3:0] fifo_rdata;                  // Data read from FIFO
    wire              fifo_empty;                  // FIFO is empty
    // FIFO Controls
    reg               arm_fc_r1, arm_fc;           // Arm in the frame clock domain
    reg               fifo_rrst_n;                 // The FIFO's read side is emptied while not armed
    reg               fifo_wopen;                  // The FIFO's write side is out of reset
    reg               fifo_wrst, fifo_wrst_r1, fifo_wrst_r2;

    //---------------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //---------------------------------------------------------------------------------------------
    // The FIFO is still held in reset for three clocks after arm rises. Nothing is accepted
    // until it is out of reset, or the first symbols of the transmission would be lost.
    assign axis_sym_ready      = arm & fifo_wopen & ~fifo_almost_full;
    assign axis_sym_i_ready    = axis_sym_ready;
    assign axis_sym_q_ready    = axis_sym_ready;
    assign axis_sym_sop        = axis_sym_q_sop | axis_sym_i_sop | axis_sym_sop_r;
    assign axis_sym_q_new      = axis_sym_q_valid & axis_sym_q_strobe;
    assign axis_sym_q_now      = axis_sym_q_new ? axis_sym_q_data : axis_sym_q_data_r;

    // Symbol/Waveform Mapings
    always @* begin
        case ({axis_sym_i_ena, axis_sym_q_ena})
            2'b10:   symbol_c = axis_sym_i_data ? PSIN : NSIN;
            2'b01:   symbol_c = axis_sym_q_now  ? PCOS : NCOS;
            // PSIN_PCOS, PSIN_NCOS, NSIN_PCOS, NSIN_NCOS
            default: symbol_c = {1'b0, axis_sym_i_data, axis_sym_q_now};
        endcase
    end

    //---------------------------------------------------------------------------------------------
    // Syncnronous Logic
    //---------------------------------------------------------------------------------------------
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

    // The symbol accepted together with the start-of-packet marker is the first symbol of the
    // packet: it is written like any other, with bit 3 set. A marker raised while no symbol is
    // valid is kept for the next symbol.
    always_ff @(posedge axis_sym_clk, posedge axis_sym_rst) begin
        if (axis_sym_rst) begin
            axis_sym_q_data_r     <= 1'b0;
            axis_sym_sop_r        <= 1'b0;
            fifo_wvalid_r         <= 1'b0;
            fifo_wdata_r          <= 4'd0;
        end
        // We are transmitting tones. We assert ready even though
        // we aren't pulling from the I or Q AXI-Stream.
        else if (axis_sym_ready & tone_enable_r) begin
            axis_sym_sop_r        <= 1'b0;
            fifo_wvalid_r         <= 1'b1;
            fifo_wdata_r          <= {axis_sym_sop, 1'b1, tone_select_r};
        end
        // Every I symbol makes one waveform symbol. Q runs at 1/10th of the rate: a new Q
        // symbol is captured and used for the I symbols that come without one.
        else if (axis_sym_ready) begin
            fifo_wvalid_r         <= axis_sym_i_valid;
            axis_sym_sop_r        <= axis_sym_sop & ~axis_sym_i_valid;
            if (axis_sym_i_valid) begin
                axis_sym_q_data_r <= axis_sym_q_now;
                fifo_wdata_r      <= {axis_sym_sop, symbol_c};
            end
        end
        else begin
            fifo_wvalid_r         <= 1'b0;
            if (~arm) axis_sym_sop_r <= 1'b0;
        end
    end

    always @(posedge axis_sym_clk, posedge axis_sym_rst)
        if (axis_sym_rst) begin
            fifo_wdata  <= 4'd0;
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
            fifo_wopen   <= 1'b0;
        end
        else begin
            fifo_wrst_r2 <= ~arm;
            fifo_wrst_r1 <= fifo_wrst_r2;
            fifo_wrst    <= fifo_wrst_r1;
            fifo_wopen   <= ~fifo_wrst_r1;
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
    // One symbol is fetched ahead into axis_fc_s_next. In a clock with axis_fc_s_ready the wave
    // mux takes the samples after the chip boundary from axis_fc_s_next. It picks the waveform
    // for that whole frame by axis_fc_s_curr one clock later, so axis_fc_s_curr changes in the
    // second clock after the boundary. If no symbol has arrived by then, axis_fc_s_next still
    // equals the symbol being played, which is repeated for another chip.
    assign fifo_rena = arm_fc & ~fifo_empty & ~fifo_rvalid & ~axis_fc_s_valid;

    always_ff @(posedge axis_fc_clk, posedge axis_fc_rst) begin
        if (axis_fc_rst) begin
            arm_fc_r1             <= 1'b0;
            arm_fc                <= 1'b0;
            fifo_rrst_n           <= 1'b0;
        end
        else begin
            arm_fc_r1             <= arm;
            arm_fc                <= arm_fc_r1;
            fifo_rrst_n           <= arm_fc_r1;
        end
    end

    always_ff @(posedge axis_fc_clk, posedge axis_fc_rst) begin
        if (axis_fc_rst) begin
            fifo_rvalid           <= 1'b0;
            symbol_curr           <= 3'b000;
            playing               <= 1'b0;
            axis_fc_s_curr        <= 3'b000;
            axis_fc_s_next        <= 3'b000;
            axis_fc_s_sop         <= 1'b0;
            axis_fc_s_valid       <= 1'b0;
        end
        else if (~arm_fc) begin
            fifo_rvalid           <= 1'b0;
            symbol_curr           <= 3'b000;
            playing               <= 1'b0;
            axis_fc_s_curr        <= 3'b000;
            axis_fc_s_next        <= 3'b000;
            axis_fc_s_sop         <= 1'b0;
            axis_fc_s_valid       <= 1'b0;
        end
        else begin
            fifo_rvalid           <= fifo_rena;
            axis_fc_s_curr        <= symbol_curr;
            if (axis_fc_s_ready & axis_fc_s_valid) begin
                symbol_curr       <= axis_fc_s_next;
                playing           <= 1'b1;
                axis_fc_s_sop     <= 1'b0;
                axis_fc_s_valid   <= 1'b0;
            end
            else if (fifo_rvalid) begin
                axis_fc_s_sop     <= fifo_rdata[3];
                axis_fc_s_next    <= fifo_rdata[2:0];
                axis_fc_s_valid   <= 1'b1;
                // The wave mux changes waveform inside a frame only within a mode: I and Q
                // (0xx), I only (10x) or Q only (11x). The idle code follows the first symbol.
                if (~playing) symbol_curr <= {fifo_rdata[2], fifo_rdata[2] & fifo_rdata[1], 1'b0};
            end
        end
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
        .o_full        (                      ), // [O][1] FIFO is full
        .o_almost_full ( fifo_almost_full     ), // [O][1] FIFO is almost full (Based on Watermark)
        //---------------------------------------//------------------------------------------------
        // Read interface (rclk domain)          // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .i_rclk        ( axis_fc_clk          ), // [I][1] Core Clock
        .i_rrst_n      ( fifo_rrst_n          ), // [I][1] Emptied while not armed
        .i_rena        ( fifo_rena            ), // [I][1] Read from FIFO
        .o_rdat        ( fifo_rdata           ), // [O][W] Data read from FIFO
        .o_empty       ( fifo_empty           ), // [O][1] FIFO is empty
        .o_almost_empty(                      ));// [O][1] Unused

endmodule : symbol_interface
`default_nettype wire
