//-------------------------------------------------------------------------------------------------
// Author: Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
//
// I. Why This Won't Work the Way We Expect
// Let's take a super simplified version of the signal generation with easy-to-work-with numbers,
// as an illustration of what goes wrong when A_SCX and A_SCY are assumed to be constant.
//
// Suppose we have a waveform we are generating that requires 34.0 samples per chip. If we're still
// doing 16-samples per clock, then per the math there are 2.125 clocks per wave (G_CpW).
//
// With this number then, using the calculations in the Python script, we get:
// A_SCX = 16 * 0.125 =  2
// A_SCY = 16 - A_SCX = 14
//

// But suppose we're sending out data chips {X, Y, Z, ...}. The individual samples would go out with
// the following JESD writes (16 samples per JESD clock):
//
// JESD Write 0: {X, X, X, X, X, X, X, X, X, X, X, X, X, X, X, X}
// JESD Write 1: {X, X, X, X, X, X, X, X, X, X, X, X, X, X, X, X}
// JESD Write 2: {X, X, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y}
// JESD Write 3: {Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y, Y}
// JESD Write 4: {Y, Y, Y, Y, Z, Z, Z, Z, Z, Z, Z, Z, Z, Z, Z, Z}
// ...
//
// By the time of JESD Write 4, the A_SCX and A_SCY we calculated earlier are no longer correct. In
// fact, if we project this forward in time to all future bits, you'll see that exact index where
// the chip changeover happens within the 16-sample JESD frame is continuously moving around.
//
// Of course, in this simple example I chose nice round integers, and for what you're doing in the
// non-commensurate rate symbol mapper, there are lots of decimals as well. But the fundamental
// principle remains the same.
//
// II. How to Do This Instead?
// So now you're probably wondering.. if A_SCX and A_SCY aren't fixed, then how do we keep track of
// when the chip transition happens on-the-fly?
//
// It's actually surprisingly elegant given our numbers. Back to real-world numbers for R-GPS,
// we've got 154 waves per P-chip. Conveniently that's a nice exact integer.
//
// Each cycle through your LUT is exactly 1 wave. So, if there is a counter on the # of times the
// phase accumulator has cycled through a given row in the lookup table, once that counter hits 154
// (0-indexed), that means it's time to read in the next chip and switch to a new row in the LUT.
// This counter would increment every time your phase accumulator's MSbit transitions from 1=>0,
// since that represents completion of one wave.
//
// (All of the above holds for C/A too, except with a factor of 10.)
//-------------------------------------------------------------------------------------------------
`default_nettype none
module wave_mux
#(  //--------------------------------------------//-----------------------------------------------
    // Parameters                                 // Descriptions
    //--------------------------------------------//-----------------------------------------------
    parameter int    J_S     = 16,                // Samples per clock
    parameter int    J_Np    = 16,                // Sample Width + padding
    parameter int    J_FCbps = J_S*J_Np,          // Bits per JESD Frame Clock
    parameter int    G_CpC   = 36,                // Clocks Per Chip
    parameter int    G_CpCW  = $clog2(G_CpC),     // Clocks Per Chip width in bits
    parameter int    G_WpC   = 20,                // GPS Waves Per Chip
    parameter int    A_SCX   = 10,                // Last X Samples for the last part of the current chip
    parameter int    A_SCY   = 6,                 // First Y Samples for the beginning part of the next chip
    parameter int    A_PAW   = 48,                // Phase Accumulator Width in bits
    parameter int    A_PAS   = 2**A_PAW,          // Number of Phase Accumulator Steps
    parameter int    A_LAW   = 12,                // Phase LUT index width in bits
    parameter int    A_LAS   = 2**A_LAW,          // Number of LUT Accumulaor Steps
    parameter        psin_fname      = "inc/psin.vh",
    parameter        nsin_fname      = "inc/nsin.vh",
    parameter        pcos_fname      = "inc/pcos.vh",
    parameter        ncos_fname      = "inc/ncos.vh",
    parameter        psin_pcos_fname = "inc/psin_pcos.vh",
    parameter        psin_ncos_fname = "inc/psin_ncos.vh",
    parameter        nsin_pcos_fname = "inc/nsin_pcos.vh",
    parameter        nsin_ncos_fname = "inc/nsin_ncos.vh"
)  (//--------------------------------------------//-----------------------------------------------
    // Global Signals                             // Descriptions
    //--------------------------------------------//-----------------------------------------------
    input  wire                axis_fc_clk,       // AXI-Stream JESD Frame Clock
    input  wire                axis_fc_rst,       // AXI-Stream JESD Frame Reset (Active-High)
    input  wire                arm,               // AXI-Stream ARM Signal (Active-High)
    //--------------------------------------------//-----------------------------------------------
    // Symbol Interface                           // Descriptions
    //--------------------------------------------//-----------------------------------------------
    input  wire                axis_fc_s_sop,     // AXI Stream Start of Packet
    output wire                axis_fc_s_ready,   // AXI Stream target is ready to accept data
    input  wire                axis_fc_s_valid,   // AXI Stream initiatior has valid data
    input  wire [         2:0] axis_fc_s_next,    // AXI Stream initiator data (Next Symbol)
    input  wire [         2:0] axis_fc_s_curr,    // AXI Stream initiator data (Current Symbol)
    //--------------------------------------------//-----------------------------------------------
    // Phase Accumulator Interface                // Descriptions
    //--------------------------------------------//-----------------------------------------------
    input  wire [  A_LAW-1:0] axis_fc_phase[J_S-1:0], // AXI-Stream SerDes Sample Indices
    //--------------------------------------------//-----------------------------------------------
    // SerDes Interface                           // Descirptions
    //--------------------------------------------//-----------------------------------------------
    input  wire               axis_fc_ready,      // AXI Stream target is ready to accept data
    output wire               axis_fc_valid,      // AXI Stream initiatior has valid data
    output wire               axis_fc_sop,        // AXI Stream Start of Packet
    output wire [J_FCbps-1:0] axis_fc_data        // AXI Stream initiator data (JESD Samples)
);

    //---------------------------------------------------------------------------------------------
    // Local Parameters
    //---------------------------------------------------------------------------------------------
    // Symbol/Waveform Mapings                    //-----------------------------------------------
    localparam bit [2:0] PSIN = 3'b100;           // + SIN GPS Waveform
    localparam bit [2:0] NSIN = 3'b101;           // - SIN GPS Waveform
    localparam bit [2:0] PCOS = 3'b110;           // + COS GPS Waveform
    localparam bit [2:0] NCOS = 3'b111;           // - COS GPS Waveform
    localparam bit [2:0] PSIN_PCOS = 3'b011;      // + SIN + COS GPS Waveform
    localparam bit [2:0] NSIN_PCOS = 3'b001;      // - SIN + COS GPS Waveform
    localparam bit [2:0] PSIN_NCOS = 3'b010;      // + SIN - COS GPS Waveform
    localparam bit [2:0] NSIN_NCOS = 3'b000;      // - SIN - COS GPS Waveform
    localparam int       PPD = 4;                 // Phase Pipeline Delay

    //---------------------------------------------------------------------------------------------
    // Local Nets
    //---------------------------------------------------------------------------------------------
    // Sample RAMs                                //-----------------------------------------------
    reg  [   J_Np-1:0] psin[A_LAS];               // + SIN Waveform Sample RAM
    reg  [   J_Np-1:0] nsin[A_LAS];               // - SIN Waveform Sample RAM
    reg  [   J_Np-1:0] pcos[A_LAS];               // + COS Waveform Sample RAM
    reg  [   J_Np-1:0] ncos[A_LAS];               // - COS Waveform Sample RAM
    reg  [   J_Np-1:0] psin_pcos[A_LAS];          // + SIN + COS Waveform Sample RAM
    reg  [   J_Np-1:0] psin_ncos[A_LAS];          // + SIN - COS Waveform Sample RAM
    reg  [   J_Np-1:0] nsin_pcos[A_LAS];          // - SIN + COS Waveform Sample RAM
    reg  [   J_Np-1:0] nsin_ncos[A_LAS];          // - SIN - COS Waveform Sample RAM
    // Flopped Sample Streams                     //-----------------------------------------------
    reg  [J_FCbps-1:0] axis_psin_data;            // + SIN Wave/Chip Aligned Waveform
    reg  [J_FCbps-1:0] axis_pcos_data;            // + COS Wave/Chip Aligned Waveform
    reg  [J_FCbps-1:0] axis_nsin_data;            // - SIN Wave/Chip Aligned Waveform
    reg  [J_FCbps-1:0] axis_ncos_data;            // - COS Wave/Chip Aligned Waveform
    reg  [J_FCbps-1:0] axis_psin_pcos_data;       // + SIN + COS Wave/Chip Aligned Waveform
    reg  [J_FCbps-1:0] axis_psin_ncos_data;       // + SIN - COS Wave/Chip Aligned Waveform
    reg  [J_FCbps-1:0] axis_nsin_pcos_data;       // - SIN + COS Wave/Chip Aligned Waveform
    reg  [J_FCbps-1:0] axis_nsin_ncos_data;       // - SIN - COS Wave/Chip Aligned Waveform
    reg  [   J_Np-1:0] psin_r     [5][J_S-1:0];   // + SIN Flip-Flops for timing improvement
    reg  [   J_Np-1:0] nsin_r     [5][J_S-1:0];   // - SIN Flip-Flops for timing improvement
    reg  [   J_Np-1:0] pcos_r     [5][J_S-1:0];   // + COS Flip-Flops for timing improvement
    reg  [   J_Np-1:0] ncos_r     [5][J_S-1:0];   // - COS Flip-Flops for timing improvement
    reg  [   J_Np-1:0] psin_pcos_r[5][J_S-1:0];   // + SIN + COS Flip-Flops for timing improvement
    reg  [   J_Np-1:0] psin_ncos_r[5][J_S-1:0];   // + SIN - COS Flip-Flops for timing improvement
    reg  [   J_Np-1:0] nsin_pcos_r[5][J_S-1:0];   // - SIN + COS Flip-Flops for timing improvement
    reg  [   J_Np-1:0] nsin_ncos_r[5][J_S-1:0];   // - SIN - COS Flip-Flops for timing improvement
    // AXI-Stream Buffer Interface                //-----------------------------------------------
    wire               axis_fc_prebuf_ready;      // AXI-Stream Prebuffer Ready
    reg                axis_fc_prebuf_valid;      // AXI-Stream Prebuffer Valid
    reg                axis_fc_prebuf_sop;        // AXI-Stream Prebuffer Start of Packet
    reg                axis_fc_sop_r;             // The packet's first frame has not been taken yet
    wire               axis_fc_prebuf_load;       // The prebuffer takes a new frame
    reg  [J_FCbps-1:0] axis_fc_prebuf_data;       // AXI-Stream Prebuffer Data
    wire [J_FCbps  :0] axis_fc_data_w;            // AXI-Stream Data Width
    reg  [  A_LAW-1:0] axis_fc_phase_prev;        // AXI-Stream Phase Previous
    reg                wave_change_r[J_S-1:0];    // AXI-Stream Waveform Change Register
    reg  [        7:0] wave_count_r[J_S-1:0];     // AXI-Stream Waveform Count Register
    reg  [        7:0] wave_count_c[J_S-1:0];     // AXI-Stream Waveform Count Current
    reg  [        7:0] current_wave_count_r;      // AXI-Stream Current Waveform Count Register
    reg  [    J_S-1:0] wave_next;                 // AXI-Stream Next Waveform
    reg                arm_r1, arm_r2;            // Synchronized ARM signal
    wire               arm_w;                     // AXI-Stream ARM Signal (Active-High)

    //---------------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //---------------------------------------------------------------------------------------------
    assign axis_fc_sop      = axis_fc_data_w[J_FCbps];
    assign axis_fc_data     = axis_fc_data_w[J_FCbps-1:0];
    assign axis_fc_s_ready  = arm_w & wave_next[J_S-1];
    assign arm_w            = arm_r2;
    assign axis_fc_prebuf_load = ~axis_fc_prebuf_valid | axis_fc_prebuf_ready;

    //---------------------------------------------------------------------------------------------
    // Synchronous Logic
    //---------------------------------------------------------------------------------------------
    always @(posedge axis_fc_clk) arm_r1  <= arm;
    always @(posedge axis_fc_clk) arm_r2  <= arm_r1;

    //---------------------------------------------------------------------------------------------
    // WAVE DETECTION WAVE DETECTION WAVE DETECTION WAVE DETECTION WAVE DETECTION WAVE DETECTION WA
    //---------------------------------------------------------------------------------------------
    // STAGE 1 STAGE 1 STAGE 1 STAGE 1 STAGE 1 STAGE 1 STAGE 1 STAGE 1 STAGE 1 STAGE 1 STAGE 1 STAG
    // He we are scanning for the end of one wave and the beginning of another. This is done by
    // checking if the last bit of the phase index is going from a 1 to a 0. This means we are at
    // the end of the waveform sample ram and we are starting over.


    // We are looking to see when we go from the MSB os the sample_index (or 12 MSB's of the 
    // axis_fc_phase) goes from 1 to 0. This means we are starting over at the beginning of the
    // Wave-Form RAM. So, this would count as a wave. We need to transmit G_WpC number of Waves
    // per Chip.
    // 32870ns
    //                 |___     |___     |___     |___     |___     |___     |___     |___     |
    // axis_fc_clk     |   \___/|   \___/|   \___/|   \___/|   \___/|   \___/|   \___/|   \___/|  
    //                 |        |        |        |        |        |        |        |        |
    //                 |        | _______|________|________|        |        | _______|________|
    // prev_phase[11]  |________|/       |        |        |\___X___|________|/       |        |
    //                 |        |        |        |        |        |        |        |        |
    //                 | _______|________|        |        |        | _______|________|        |
    // phase[ 0][11]   |/       |        |\___X___|___X____|________|/       |        |\___X___|
    //                 |        |        | 0x0001 | 0x0001 |        |        |        | 0x0001 |
    //                 | _______|        |        |        | _______|________|        |        |
    // phase[ 1][11]   |/       |___X____|________|________|/       |        |\__X____|________|
    //                 |        | 0x0002 |        |        |        |        | 0x0002 |        |
    //                 |        |        | _______|________|________|        |        | _______|
    // phase[ 2][11]   |___X____|________|/       |        |        |\___X___|________|/       |
    //                 | 0x0004 |        |        |        |        | 0x0004 |        |        |
    //                 |        |        |        |        |        |        |        |        |
    //                   . . .  . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . .
    //                   . . .  . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . .
    //                 |        |        |        |        |        |        |        |        |
    //                 |        | _______|________|________|        |        | _______|________|
    // phase[14][11]   |________|/       |        |        |\___X___|________|/       |        |
    //                 |        |        |        |        | 0x4000 |        |        |        |
    //                 | _______|________|________|        |        | _______|________|________|
    // phase[15][11]   |/       |        |        |\___X___|________|/       |        |        |
    //                 |        |        |        | 0x8000 |        |        |        |        |
    //                 |________|________|________|________|________|________|________|________|
    // wave_change_r   |<0x4488>|<0x2444>|<0x2222>|<0x1111>|<0x8889>|<0x4448>|<0x2444>|<0x2222>|
    //                 |        |        |        |        |        |        |        |        |
    always_ff @(posedge axis_fc_clk) begin
        axis_fc_phase_prev <= axis_fc_phase[J_S-1];
    end

    genvar a;
    generate for(a = 0; a < J_S; a = a + 1) begin : WAVE_CHANGE
        always_ff @(posedge axis_fc_clk) begin
            if (a  > 0) wave_change_r[a] <= (axis_fc_phase     [4'(  a-4'd1)][A_LAW-1] & ~axis_fc_phase[a][A_LAW-1]);
            // We need to remember that last phase index from the previous clock cycle.
            else        wave_change_r[0] <= (axis_fc_phase_prev              [A_LAW-1] & ~axis_fc_phase[0][A_LAW-1]);
        end

        always_ff @(posedge axis_fc_clk) begin
            psin_r     [0][a] <= psin     [axis_fc_phase[a]];
            nsin_r     [0][a] <= nsin     [axis_fc_phase[a]];
            pcos_r     [0][a] <= pcos     [axis_fc_phase[a]];
            ncos_r     [0][a] <= ncos     [axis_fc_phase[a]];
            psin_pcos_r[0][a] <= psin_pcos[axis_fc_phase[a]];
            psin_ncos_r[0][a] <= psin_ncos[axis_fc_phase[a]];
            nsin_pcos_r[0][a] <= nsin_pcos[axis_fc_phase[a]];
            nsin_ncos_r[0][a] <= nsin_ncos[axis_fc_phase[a]];        
        end
    end
    endgenerate
    
    //---------------------------------------------------------------------------------------------
    // STAGE 2 STAGE 2 STAGE 2 STAGE 2 STAGE 2 STAGE 2 STAGE 2 STAGE 2 STAGE 2 STAGE 2 STAGE 2 STAG
    // Count the total number of waves seen over the current 16-samples for the current frame
    // clock (and the last sample of the previous frame clock)
    //                  |___     |___     |___     |___     |___     |___     |___     |___     |
    // axis_fc_clk      |   \___/|   \___/|   \___/|   \___/|   \___/|   \___/|   \___/|   \___/|  
    //                  |        |        |        |        |        |        |        |        |
    //                  |________|________|________|________|________|________|________|________|
    // wave_change_r    |<0x4488>|<0x2444>|<0x2222>|<0x1111>|<0x8889>|<0x4448>|<0x2444>|<0x2222>|
    //                  |        |        |        |        |        |        |        |        |
    // wave_count_c[ 0] |   0    |   0    |    0   |   1    |    1   |   0    |   0    |   0    |
    // wave_count_c[ 1] |   0    |   0    |    1   |   1    |    1   |   0    |   0    |   1    |
    // wave_count_c[ 2] |   0    |   1    |    1   |   1    |    1   |   0    |   1    |   1    |
    // wave_count_c[ 3] |   1    |   1    |    1   |   1    |    2   |   1    |   1    |   1    |
    // wave_count_c[ 4] |   1    |   1    |    1   |   2    |    2   |   1    |   1    |   1    |
    //                   . . .  . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . .
    //                   . . .  . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . .
    // wave_count_c[11] |   3    |   3    |    3   |   3    |    3   |   3    |   3    |   3    |
    // wave_count_c[12] |   3    |   3    |    3   |   4    |    3   |   3    |   3    |   3    |
    // wave_count_c[13] |   3    |   3    |    4   |   4    |    3   |   3    |   4    |   4    |
    // wave_count_c[14] |   4    |   4    |    4   |   4    |    3   |   4    |   4    |   4    |
    // wave_count_c[15] |   4    |   4    |    4   |   4    |    4   |   4    |   4    |   4    |
    //
    genvar b;
    generate for(b = 0; b < J_S; b = b + 1) begin : WAVE_COUNT
        always @* begin
            if      (b == 0) wave_count_c[b] = wave_change_r[0];
            else if (b  > 0) wave_count_c[b] = wave_change_r[b] + wave_count_c[4'(b-4'd1)];
        end

        always_ff @(posedge axis_fc_clk) begin
            wave_count_r[b] <= wave_count_c[b];
        end

        always_ff @(posedge axis_fc_clk) begin
            psin_r     [1][b] <= psin_r     [0][b];
            nsin_r     [1][b] <= nsin_r     [0][b];
            pcos_r     [1][b] <= pcos_r     [0][b];
            ncos_r     [1][b] <= ncos_r     [0][b];
            psin_pcos_r[1][b] <= psin_pcos_r[0][b];
            psin_ncos_r[1][b] <= psin_ncos_r[0][b];
            nsin_pcos_r[1][b] <= nsin_pcos_r[0][b];
            nsin_ncos_r[1][b] <= nsin_ncos_r[0][b]; 
        end
    end
    endgenerate

    //---------------------------------------------------------------------------------------------
    // STAGE 3 STAGE 3 STAGE 3 STAGE 3 STAGE 3 STAGE 3 STAGE 3 STAGE 3 STAGE 3 STAGE 3 STAGE 3 STAG
    always @(posedge axis_fc_clk, posedge axis_fc_rst) begin
        if (axis_fc_rst) begin
            current_wave_count_r <= 'd0;
        end
        else if ((current_wave_count_r + wave_count_r[J_S-1]) < G_WpC) begin
            current_wave_count_r <= current_wave_count_r + wave_count_r[J_S-1];
        end
        else begin
            current_wave_count_r <= (current_wave_count_r + wave_count_r[J_S-1]) - G_WpC;
        end
    end

    genvar c;
    generate for(c = 0; c < J_S; c = c + 1) begin : WAVE_SELECT
        always @(posedge axis_fc_clk) begin
            // 04/09/2025 @ 10:23AM — reverted: >= is correct for chip boundary at G_WpC waves
            if ((current_wave_count_r + wave_count_r[c]) >= G_WpC) begin
                wave_next[c] <= 1'b1;
            end
            else begin
                wave_next[c] <= 1'b0;
            end
        end

        always_ff @(posedge axis_fc_clk) begin
            psin_r     [2][c] <= psin_r     [1][c];
            nsin_r     [2][c] <= nsin_r     [1][c];
            pcos_r     [2][c] <= pcos_r     [1][c];
            ncos_r     [2][c] <= ncos_r     [1][c];
            psin_pcos_r[2][c] <= psin_pcos_r[1][c];
            psin_ncos_r[2][c] <= psin_ncos_r[1][c];
            nsin_pcos_r[2][c] <= nsin_pcos_r[1][c];
            nsin_ncos_r[2][c] <= nsin_ncos_r[1][c]; 
        end

        always_ff @(posedge axis_fc_clk) begin
            psin_r     [3][c] <= psin_r     [2][c];
            nsin_r     [3][c] <= nsin_r     [2][c];
            pcos_r     [3][c] <= pcos_r     [2][c];
            ncos_r     [3][c] <= ncos_r     [2][c];
            psin_pcos_r[3][c] <= psin_pcos_r[2][c];
            psin_ncos_r[3][c] <= psin_ncos_r[2][c];
            nsin_pcos_r[3][c] <= nsin_pcos_r[2][c];
            nsin_ncos_r[3][c] <= nsin_ncos_r[2][c]; 
        end        
        always_ff @(posedge axis_fc_clk) begin
            psin_r     [4][c] <= psin_r     [3][c];
            nsin_r     [4][c] <= nsin_r     [3][c];
            pcos_r     [4][c] <= pcos_r     [3][c];
            ncos_r     [4][c] <= ncos_r     [3][c];
            psin_pcos_r[4][c] <= psin_pcos_r[3][c];
            psin_ncos_r[4][c] <= psin_ncos_r[3][c];
            nsin_pcos_r[4][c] <= nsin_pcos_r[3][c];
            nsin_ncos_r[4][c] <= nsin_ncos_r[3][c]; 
        end                
    end
    endgenerate
    
    //---------------------------------------------------------------------------------------------
    // WAVEFORM MUX WAVEFORM MUX WAVEFORM MUX WAVEFORM MUX WAVEFORM MUX WAVEFORM MUX WAVEFORM MUX W    
    genvar m;
    generate for (m = 0; m < J_S; m = m + 1) begin : PSIN_PCOS_11
        always_ff @(posedge axis_fc_clk) begin : FLOP_BLOCK
            if (wave_next[m]) begin
                case (axis_fc_s_next)
                    PSIN_PCOS: axis_psin_pcos_data[(J_Np*(m+1))-1:J_Np*m] <= psin_pcos_r[3][m];
                    PSIN_NCOS: axis_psin_pcos_data[(J_Np*(m+1))-1:J_Np*m] <= psin_ncos_r[3][m];
                    NSIN_PCOS: axis_psin_pcos_data[(J_Np*(m+1))-1:J_Np*m] <= nsin_pcos_r[3][m];
                    NSIN_NCOS: axis_psin_pcos_data[(J_Np*(m+1))-1:J_Np*m] <= nsin_ncos_r[3][m];
                    default:   axis_psin_pcos_data[(J_Np*(m+1))-1:J_Np*m] <= psin_pcos_r[3][m];
                endcase
            end
            else begin
                axis_psin_pcos_data[(J_Np*(m+1))-1:J_Np*m] <= psin_pcos_r[3][m];
            end
        end : FLOP_BLOCK
    end : PSIN_PCOS_11
    endgenerate

    genvar n;
    generate for (n = 0; n < J_S; n = n + 1) begin : PSIN_NCOS_10
        always_ff @(posedge axis_fc_clk) begin : FLOP_BLOCK
            if (wave_next[n]) begin
                case (axis_fc_s_next)
                    PSIN_PCOS: axis_psin_ncos_data[(J_Np*(n+1))-1:J_Np*n] <= psin_pcos_r[3][n];
                    PSIN_NCOS: axis_psin_ncos_data[(J_Np*(n+1))-1:J_Np*n] <= psin_ncos_r[3][n];
                    NSIN_PCOS: axis_psin_ncos_data[(J_Np*(n+1))-1:J_Np*n] <= nsin_pcos_r[3][n];
                    NSIN_NCOS: axis_psin_ncos_data[(J_Np*(n+1))-1:J_Np*n] <= nsin_ncos_r[3][n];
                    default:   axis_psin_ncos_data[(J_Np*(n+1))-1:J_Np*n] <= psin_ncos_r[3][n];
                endcase
            end
            else begin
                axis_psin_ncos_data[(J_Np*(n+1))-1:J_Np*n] <= psin_ncos_r[3][n];
            end
        end : FLOP_BLOCK
    end : PSIN_NCOS_10
    endgenerate

    genvar o;
    generate for (o = 0; o < J_S; o = o + 1) begin : NSIN_NCOS_00
        always_ff @(posedge axis_fc_clk) begin : FLOP_BLOCK
            if (wave_next[o]) begin
                case (axis_fc_s_next)
                    PSIN_PCOS: axis_nsin_ncos_data[(J_Np*(o+1))-1:J_Np*o] <= psin_pcos_r[3][o];
                    PSIN_NCOS: axis_nsin_ncos_data[(J_Np*(o+1))-1:J_Np*o] <= psin_ncos_r[3][o];
                    NSIN_PCOS: axis_nsin_ncos_data[(J_Np*(o+1))-1:J_Np*o] <= nsin_pcos_r[3][o];
                    NSIN_NCOS: axis_nsin_ncos_data[(J_Np*(o+1))-1:J_Np*o] <= nsin_ncos_r[3][o];
                    default:   axis_nsin_ncos_data[(J_Np*(o+1))-1:J_Np*o] <= nsin_ncos_r[3][o];
                endcase
            end
            else begin
                axis_nsin_ncos_data[(J_Np*(o+1))-1:J_Np*o] <= nsin_ncos_r[3][o];
            end
        end : FLOP_BLOCK
    end : NSIN_NCOS_00
    endgenerate

    genvar p;
    generate for (p = 0; p < J_S; p = p + 1) begin : NSIN_PCOS_01
        always_ff @(posedge axis_fc_clk) begin : FLOP_BLOCK    
            if (wave_next[p]) begin
                case (axis_fc_s_next)
                    PSIN_PCOS:  axis_nsin_pcos_data[(J_Np*(p+1))-1:J_Np*p] <= psin_pcos_r[3][p];
                    PSIN_NCOS:  axis_nsin_pcos_data[(J_Np*(p+1))-1:J_Np*p] <= psin_ncos_r[3][p];
                    NSIN_PCOS:  axis_nsin_pcos_data[(J_Np*(p+1))-1:J_Np*p] <= nsin_pcos_r[3][p];
                    NSIN_NCOS:  axis_nsin_pcos_data[(J_Np*(p+1))-1:J_Np*p] <= nsin_ncos_r[3][p];
                    default:    axis_nsin_pcos_data[(J_Np*(p+1))-1:J_Np*p] <= nsin_pcos_r[3][p];
                endcase
                end
                else begin
                    axis_nsin_pcos_data[(J_Np*(p+1))-1:J_Np*p] <= nsin_pcos_r[3][p];
                end
            end : FLOP_BLOCK
    end : NSIN_PCOS_01
    endgenerate

    genvar q;
    generate for (q = 0; q < J_S; q = q + 1) begin : PSIN_100
        always_ff @(posedge axis_fc_clk) begin : FLOP_BLOCK    
            if (wave_next[q]) begin
                case (axis_fc_s_next)
                    PSIN: axis_psin_data[(J_Np*(q+1))-1:J_Np*q] <= psin_r[3][q];
                    NSIN: axis_psin_data[(J_Np*(q+1))-1:J_Np*q] <= nsin_r[3][q];
                    default: axis_psin_data[(J_Np*(q+1))-1:J_Np*q] <= psin_r[3][q];
                endcase
                end
                else begin
                    axis_psin_data[(J_Np*(q+1))-1:J_Np*q] <= psin_r[3][q];
                end
            end : FLOP_BLOCK
    end : PSIN_100
    endgenerate

    genvar r;
    generate for (r = 0; r < J_S; r = r + 1) begin : NSIN_101
        always_ff @(posedge axis_fc_clk) begin : FLOP_BLOCK    
            if (wave_next[r]) begin
                case (axis_fc_s_next)
                    PSIN: axis_nsin_data[(J_Np*(r+1))-1:J_Np*r] <= psin_r[3][r];
                    NSIN: axis_nsin_data[(J_Np*(r+1))-1:J_Np*r] <= nsin_r[3][r];
                    default: axis_nsin_data[(J_Np*(r+1))-1:J_Np*r] <= nsin_r[3][r];
                endcase
                end
                else begin
                    axis_nsin_data[(J_Np*(r+1))-1:J_Np*r] <= nsin_r[3][r];
                end
            end : FLOP_BLOCK
    end : NSIN_101
    endgenerate

    genvar s;
    generate for (s = 0; s < J_S; s = s + 1) begin : PCOS_110
        always_ff @(posedge axis_fc_clk) begin : FLOP_BLOCK    
            if (wave_next[s]) begin
                case (axis_fc_s_next)
                    PCOS: axis_pcos_data[(J_Np*(s+1))-1:J_Np*s] <= pcos_r[3][s];
                    NCOS: axis_pcos_data[(J_Np*(s+1))-1:J_Np*s] <= ncos_r[3][s];
                    default: axis_pcos_data[(J_Np*(s+1))-1:J_Np*s] <= pcos_r[3][s];
                endcase
                end
                else begin
                    axis_pcos_data[(J_Np*(s+1))-1:J_Np*s] <= pcos_r[3][s];
                end
            end : FLOP_BLOCK
    end : PCOS_110
    endgenerate

    genvar t;
    generate for (t = 0; t < J_S; t = t + 1) begin : NCOS_111
        always_ff @(posedge axis_fc_clk) begin : FLOP_BLOCK    
            if (wave_next[t]) begin
                case (axis_fc_s_next)
                    PCOS: axis_ncos_data[(J_Np*(t+1))-1:J_Np*t] <= pcos_r[3][t];
                    NCOS: axis_ncos_data[(J_Np*(t+1))-1:J_Np*t] <= ncos_r[3][t];
                    default: axis_ncos_data[(J_Np*(t+1))-1:J_Np*t] <= ncos_r[3][t];
                endcase
                end
                else begin
                    axis_ncos_data[(J_Np*(t+1))-1:J_Np*t] <= ncos_r[3][t];
                end
            end : FLOP_BLOCK
    end : NCOS_111
    endgenerate


    // Start of packet: axis_fc_s_sop belongs to axis_fc_s_next, which starts inside the frame
    // of the chip boundary. That one frame carries axis_fc_sop; its samples reach the output
    // mux one clock after the boundary. The marker waits here if the sink is stalling.
    always_ff @(posedge axis_fc_clk, posedge axis_fc_rst)
        if      (axis_fc_rst)                                        axis_fc_sop_r <= 1'b0;
        else if (~arm_w)                                             axis_fc_sop_r <= 1'b0;
        else if (axis_fc_s_ready & axis_fc_s_valid & axis_fc_s_sop)  axis_fc_sop_r <= 1'b1;
        else if (axis_fc_prebuf_load)                                axis_fc_sop_r <= 1'b0;

    always_ff @(posedge axis_fc_clk, posedge axis_fc_rst)
        if (axis_fc_rst) begin
            // JESD Interface
            axis_fc_prebuf_sop   <= 1'b0;
            axis_fc_prebuf_valid <= 1'b0;
            axis_fc_prebuf_data  <= {J_FCbps{1'b0}};
        end
        else if (arm_w & axis_fc_prebuf_load) begin
            // JESD Interface
            axis_fc_prebuf_sop   <= axis_fc_sop_r;
	        axis_fc_prebuf_valid <= 1'b1;
            case (axis_fc_s_curr)
                PSIN: axis_fc_prebuf_data <= axis_psin_data;
                PCOS: axis_fc_prebuf_data <= axis_pcos_data;
                NSIN: axis_fc_prebuf_data <= axis_nsin_data;
                NCOS: axis_fc_prebuf_data <= axis_ncos_data;
                PSIN_PCOS: axis_fc_prebuf_data <= axis_psin_pcos_data;
                NSIN_PCOS: axis_fc_prebuf_data <= axis_nsin_pcos_data;
                PSIN_NCOS: axis_fc_prebuf_data <= axis_psin_ncos_data;
                NSIN_NCOS: axis_fc_prebuf_data <= axis_nsin_ncos_data;
            endcase
        end
        else if (~arm_w) begin
            // JESD Interface
            axis_fc_prebuf_valid   <= 1'b0;
            axis_fc_prebuf_sop     <= 1'b0;
            axis_fc_prebuf_data    <= {J_FCbps{1'b0}};
        end

    //---------------------------------------------------------------------------------------------
    // ROM
    //---------------------------------------------------------------------------------------------
    initial begin
        $readmemh(psin_fname, psin);
        $readmemh(nsin_fname, nsin);
        $readmemh(pcos_fname, pcos);
        $readmemh(ncos_fname, ncos);
        $readmemh(psin_pcos_fname, psin_pcos);
        $readmemh(psin_ncos_fname, psin_ncos);
        $readmemh(nsin_pcos_fname, nsin_pcos);
        $readmemh(nsin_ncos_fname, nsin_ncos);
    end

    // Legacy external `axis_register` (REG_TYPE=2 skid) replaced with in-tree
    // `axis_buffer`. DATA_WIDTH → D, reset polarity inverted (active-HIGH in
    // dds → active-LOW `axis_rst_n` for axis_buffer), and s_axis_t*/m_axis_t*
    // ports remapped to axis_in_*/axis_out_*.
    axis_buffer
    #(  //---------------------------------------//------------------------------------------------
        // Parameters                            // Descriptions
        //---------------------------------------//------------------------------------------------
        .D             ( J_FCbps + 1          )) // Width of AXI stream interfaces in bits
    u_axis_buffer                                //------------------------------------------------
    (   //---------------------------------------//------------------------------------------------
        // Global Inputs                         // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .axis_clk      ( axis_fc_clk          ), // [I][1] AXI-Stream Clock
        .axis_rst_n     ( ~axis_fc_rst         ), // [I][1] Inverted: dds drives active-HIGH
        //---------------------------------------//------------------------------------------------
        // AXI Stream input                      // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .axis_in_ready ( axis_fc_prebuf_ready ), // [O][1] AXI-Stream Prebuffer Ready
        .axis_in_valid ( axis_fc_prebuf_valid ), // [I][1] AXI-Stream Prebuffer Valid
        .axis_in_data  ({axis_fc_prebuf_sop,     // [I][1] AXI-Stream Prebuffer Start of Packet
                         axis_fc_prebuf_data} ), // [I][J] AXI-Stream Prebuffer Data
        //---------------------------------------//------------------------------------------------
        // AXI Stream output                     // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .axis_out_ready( axis_fc_ready        ), // [I][1] AXI-Stream Ready
        .axis_out_valid( axis_fc_valid        ), // [O][1] AXI-Stream Valid
        .axis_out_data ( axis_fc_data_w       ));// [O][J+1] AXI-Stream Data

endmodule : wave_mux
`default_nettype wire
