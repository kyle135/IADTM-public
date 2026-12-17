// Author: Kyle D. Gilsdorf
//-------------------------------------------------------------------------------------------------
//
// So, we maintain an accumulator tnat incremenets by A_PpS for eacn sample. Now tnis counter 
// needs to be mapped to a fixed set of samples. 
//                           Pnase Accumulator
// .---------------------------.--------------------------------------------------------------.
// |      Sample RAM Index     |                      Remainder                               |
// '---------------------------'--------------------------------------------------------------'
// (A_PAW-1)      (A_PAW-A_LAW) (A_PAW-A_LAW-1)                                              0
// 
// Sample 0 = Pnase Accumulator
// Sample 1 = Pnase Accumulator + A_PpS
// Sample 2 = Pnase Accumulator + A_PpS+ A_PpS
// Sample 3 = Pnase Accumulator + A_PpS+ A_PpS+ A_PpS
// ...
// Sample N = Pnase Accumulator + N*A_PpS
// ...
//
// Tne Sample RAM Index points to a specific sample witnin tne waveform being transmitted.
// Tne remainder allows us to maintain a fine grain accuracy over a large period of time.
// 
// In tne following example we nave cnosen D_PAS of 32 (A_LAW is 5), i.e. our sample RAM 
// consists of 32 invidual sample values to cnaracterize eacn wave, e.g. SIN, COS, -SIN, -COS, 
// etc..). If we were to compute tne sample ram indicices for tne next 8 samples we would see
// .------.----------.-------------.--------------.
// | Wave | Sample # |Sample Index | Sample Value |
// :------+----------+-------------+--------------:
// | SIN  |    0     |       0     |        0     |
// |      |    1     |       8     |    32667     |
// |      |    2     |      16     |    -5106     |
// |      |    3     |      25     |   -31857     |
// |      |    4     |       1     |    31160     |
// |      |    5     |      10     |   -12586     |
// |      |    6     |      18     |   -29177     |
// |      |    7     |      26     |    17189     |
// '------'----------'-------------'--------------'
//               
// .|<---------------------- SIN ---------------------->|<---------------------- SIN ----------
// .000000 0  0  00  1  1 111111112 2  2  22  2  2 2223300000 0  0  000 1  1 1111 11112 2  2  2
// .012345 6  7  89  0  1 234567890 1  2  34  5  6 7890101234 5  6  789 0  1 2345 67890 1  2  3
// .!............!............!...............!.........|!..............!...........!..........
// .!............Xo...........!...............!.........|!..........oo..!...........!..........
// .!.........o......o........!...............!.........|!.......o......X...........!..........
// .!......o............o.....!...............!.........|!....o............o........!..........
// .!....o................o...!...............!.........|!..o................o......!..........
// .!...o..................o..!...............!.........|!.o..................o.....!..........
// .!..o....................o.!...............!.........|!o....................o....!..........
// .!.o......................o!...............!.........|X......................o...!..........
// .X.........................X...............!........o|.........................o.!..........
// .|..........................o..............!.......o.|..........................o!..........
// .|...........................o.............!......o..|...........................X..........
// .|............................o............!.....o...|............................o.........
// .|.............................o...........!....o....|.............................o........
// .|...............................o.........!..o......|...............................o......
// .|..................................o......X..^......|..................................o...
// .|.....................................oo..^..|......|.....................................o
//               Wave 0 [ 0,  9  19, 28]      |  |
//              Distance is A_PpS in time --->|<>|
// Note: This waveform is not completely accurate. Some artistic license was taken.
`default_nettype none
module phase_accumulator
#(  //------------------------------------------------------//-------------------------------------
    // Parameters                                           // Descriptions
    //------------------------------------------------------//-------------------------------------
    // JESD Facts                                           //-------------------------------------
    parameter int unsigned     J_S     = 32'd16,            //
    // Digital Facts                                        //-------------------------------------
    parameter int unsigned     A_PAW   = 32'd48,            // Phase Accumulator width in bits
    parameter longint unsigned A_PAS   = 64'd2**A_PAW,      // Phase Accumulator max value (2^48)
    parameter int unsigned     A_LAW   = 32'd12,            // Phase LUT index width in bits
    parameter int unsigned     A_LAS   = 32'd2**A_LAW,      //
    parameter longint unsigned A_PGpWS = 64'd73906884634916 //
)  (//------------------------------------------------------//------------------------------------
    // Glogbal Signals                                      // Descriptions
    //------------------------------------------------------//------------------------------------
    input wire              axis_fc_clk,                    // AXI-Stream JESD Frame Clock
    input wire              axis_fc_rst,                    // AXI-Stream JESD Frame Reset (Active-High)
    //------------------------------------------------------//-------------------------------------
    // AXI-Stream Output                                    // Descriptions
    //------------------------------------------------------//-------------------------------------
    output reg [A_LAW-1:0] axis_fc_phase[J_S-1:0]           // Phase Accumulators
);

    //---------------------------------------------------------------------------------------------
    // Local Nets
    //---------------------------------------------------------------------------------------------
    reg [A_PAW-1:0] phase_accumulator[J_S-1:0];

    //---------------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //---------------------------------------------------------------------------------------------
    genvar j;
    generate for (j = 0; j < J_S; j = j + 1) begin : SAMPLE_INDEX_COLLECTION
        always @(posedge axis_fc_clk) axis_fc_phase[j] <= phase_accumulator[j][A_PAW-1:A_PAW-A_LAW];
    end : SAMPLE_INDEX_COLLECTION
    endgenerate

    //---------------------------------------------------------------------------------------------
    // Synchronous Logic
    //---------------------------------------------------------------------------------------------
    // NOTE: All J_S parallel phase accumulators compute their next value based on the LAST
    // accumulator (phase_accumulator[J_S-1]) from the previous clock cycle, plus their individual
    // stride ((i+1) * A_PGpWS). This ensures all J_S phases advance in lockstep, maintaining
    // correct inter-sample phase relationships across clock boundaries. The last accumulator
    // effectively carries the running total, and each sample's phase is an offset from it.
    genvar i;
    generate for (i = 0; i < J_S; i = i + 1) begin : PHASE_ACUMMULATOR_GENERATION
        always_ff @(posedge axis_fc_clk, posedge axis_fc_rst) begin
            if      (axis_fc_rst) begin
                phase_accumulator[i] <= {A_PAW{1'b0}};
            end
            else begin
                phase_accumulator[i] <= phase_accumulator[J_S-1] + 64'((i+1) * A_PGpWS);
            end
        end
    end : PHASE_ACUMMULATOR_GENERATION
    endgenerate

endmodule : phase_accumulator
`default_nettype wire
