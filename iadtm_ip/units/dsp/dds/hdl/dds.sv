//-------------------------------------------------------------------------------------------------

// Author:       Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project Name: dds
// Module Name:  dds
// Description:
//                    phase_accumulator                          wave_mux
//                .----------------------.      16x12    .-------------------.           SerDes
//                |     sample_ram_index |--------/------| sample_ram_index  |       JESD Interface
// SerDes Clock   |                      |               |                   |       .-------------
// ---------------|>                     |               |       SerDesReady |<------|
//                '----------------------'               |       SerDesValid |------>|
//                     symbol_interface                   |        SerDesData |------>|
//                .----------------------.               |                   |       |
//  P BaseBand    |                      |               |                   |     .-|>
// -------------->| I        curr_symbol |-------------->| curr_symbol       |     | '-------------
//  C/A BaseBand  |          next_symbol |-------------->| next_symbol       |     |
// -------------->| Q        cycle_index |-------------->| cycle_index       |     |
//  Configuration |                      |               |                   |     |
// -------------->| tone_enable          |          .----|>                  |     |
// -------------->| tone_select          |          |    '-------------------'     |
// Core CLock     |                      |          |                              |
// ---------------|>                     |          |                              |
// SerDes Clock   |                      |          |                              |
// ----------.----|>                     |          |                              |
//           |    '----------------------'          |                              |
//           '--------------------------------------'------------------------------'
//------------------------------------------------------------------------------------------------
import NonCommensurateSampleMapperHDL_pkg::*;

`default_nettype none
module non_commensurate_sample_mapper
#(  //----------------------------------------------------//---------------------------------------
    // Parameters                                         // Descriptions
    //----------------------------------------------------//----------------------------------------
    // AXI-Memory Mapped Clock                            //-----------------------------------------
    parameter real     AXIM_P  = 20.0,                    // 20.0ns
    parameter real     AXIM_HP = AXIM_P/2.0,              // 10.0ns
    // AXI-Stream Core Clock                              //-----------------------------------------
    parameter real     AXIS_P  = 5.0,                     //  5.0ns
    parameter real     AXIS_HP = AXIS_P/2.0,              //  2.5ns
    // AXI-Stream Frame Clock (375.00MHz)                 // 375.00MHz
    parameter real     AXIS_FP  = 2.667,                  //  2.667ns
    parameter real     AXIS_FHP = AXIS_FP/2.0,            //  1.333ns
    // AXI-Stream DAC Clock                               //------------------------------------------
    parameter real     AXIS_DP  = 2.667/16.0,             //
    parameter real     AXIS_DHP = AXIS_DP/2.0,            //
    // JESD Facts                                         //---------------------------------------
    parameter real     J_E8B10B = 1.25,                   // 8B10B Encoding Overnead
    parameter uint64_t J_LR     = 64'd15000000000,        // JESD Line Rate
    parameter uint32_t J_M      = 1,                      // Number of converters
    parameter uint32_t J_S      = 16,                     // Samples per clock
    parameter uint32_t J_N      = 16,                     // Sample Width
    parameter uint32_t J_TP     = 0,                      // Tags + Padding
    parameter uint32_t J_Np     = J_N+J_TP,               // Sample Width + padding
    parameter uint32_t J_L      = 8,                      // Number of JESD Lanes
    parameter uint64_t J_FCbps = J_Np*J_S,                // Bits Per Frame/Serdes Clock
    parameter real     J_EPBC   = J_FCbps*J_E8B10B,       // 8B10B Encoded Bits Per Frame Clock
    parameter real     J_FC     = 375000000,              // JESD Frame Clock
    parameter real     J_SPS   = J_FC*J_S,                // Samples Per Second
    // GPS Facts                                          //---------------------------------------
    parameter uint64_t G_CR    = 10230000,                // Chip Rate
    parameter uint32_t G_PW    = 12,                      // P-Code LFSR Width
    parameter uint32_t G_CW    = 10,                      // C/A-Code LFSR Width
    parameter uint64_t G_Wps   = 1575420000,              // Carrier Wave Frequency (WPS)
    parameter real     G_SpW   = J_SPS/G_Wps,             // GPS Samples Per Wave
    parameter uint32_t G_WpC   = 32'(G_Wps/G_CR),         // GPS Waves Per Chip
    parameter uint32_t G_CpC   = G_SpW*G_WpC/J_S,         // GPS Clocks Per Chip
    parameter uint32_t G_CpCW  = $clog2(G_CpC),           // Clock counter width in bits
    // Analog/DSP Facts                                   //----------------------------------------
    parameter uint32_t A_A     = (2**J_N-1)-1,            // Amplitude
    parameter uint32_t A_FSA   = (2**J_N)-1,              // Full Scale Amplitude
    parameter uint32_t A_M     = 48,                      // Code phase Granularity
    parameter uint32_t A_PAW   = A_M,                     // Phase Accumulator width in bits
    parameter uint64_t A_PAS   = 2**A_PAW,                // Maximum Phase Accumulator value
    parameter uint32_t A_LAW   = 12,                      // Phase LUT index width in bits
    parameter uint32_t A_LAS   = 2**A_LAW,                // Maximum LUT value
    parameter real     A_Fbb   = G_Wps,                   // Base Band Sample Rate
    parameter real     A_PpS   = 1/G_SpW,                 // Phase Per Sample
    parameter real     A_PGpAS = 1.0/A_PAS,               // Phase Granularity per accumulator step
    parameter real     A_PGpLS = 1.0/A_LAS,               // Phase Granularity per LUT LSb step
    parameter uint64_t A_PGpWS = A_PpS/A_PGpAS,           // Phase Granularity per Wave Sample
    parameter uint32_t A_SCX   = 10,                      // Last X Samples for the last part of the current chip
    parameter uint32_t A_SCY   =  6,                      // First Y Samples for the beginning part of the next chip
    // Waveforms                                          //---------------------------------------
    parameter        psin_fname = "inc/psin.vh",          // + SIN File Name
    parameter        nsin_fname = "inc/nsin.vh",          // - SIN File Name
    parameter        pcos_fname = "inc/pcos.vh",          // + COS File Name
    parameter        ncos_fname = "inc/ncos.vh",          // - COS File Name
    parameter        psin_pcos_fname = "inc/psin_pcos.vh",// + SIN + COS File Name
    parameter        psin_ncos_fname = "inc/psin_ncos.vh",// + SIN - COS File Name
    parameter        nsin_pcos_fname = "inc/nsin_pcos.vh",// - SIN + COS File Name
    parameter        nsin_ncos_fname = "inc/nsin_ncos.vh" // - SIN - COS File Name    
)  (//----------------------------------------------------//---------------------------------------
    // AXI-Stream Core                                    // Descriptions
    //----------------------------------------------------//---------------------------------------
    input  wire               axis_sym_clk,               // AXI-Stream Core clock
    input  wire               axis_sym_rst,               // AXI-Stream Reset (Active-High)
    //----------------------------------------------------//---------------------------------------
    // AXI-Stream Control Signals                         // Descriptions
    //----------------------------------------------------//---------------------------------------
    input  wire               arm,                        // Transmit signal in space.
    input  wire               tone_enable,                // Enable tne playback of tones (Carrier Wave no data)
    input  wire [        1:0] tone_select,                // Wnicn tone are we selecting for playback
    input  wire               tone_load,                  // Clock wide pulse indicating valid pre-arm value is valid.
    // AXI-Stream In-Phase Code                           //---------------------------------------
    input  wire               axis_sym_i_ena,             // Enable transmission of I Symbols (P ^ LNAV)
    output reg                axis_sym_i_ready,           // AXI-Stream target is ready to accept data
    input  wire               axis_sym_i_valid,           // AXI-Stream initiatior nas valid data
    input  wire               axis_sym_i_sop,             // AXI-Stream Start of Packet
    input  wire               axis_sym_i_data,            // AXI-Stream initiator data
    // AXI-Stream Quadrature Code                         //---------------------------------------
    input  wire               axis_sym_q_ena,             // Enable transmission of Q Symbols (C/A ^ LNAV)
    output reg                axis_sym_q_ready,           // AXI-Stream target is ready to accept data
    input  wire               axis_sym_q_valid,           // AXI-Stream initiatior nas valid data
    input  wire               axis_sym_q_sop,             // AXI-Stream Start of Packet
    input  wire               axis_sym_q_strobe,          // AXI-Stream Strobe (Q is 10th of the rate of I)
    input  wire               axis_sym_q_data,            // AXI-Stream initiator data
    //----------------------------------------------------//---------------------------------------
    // AXI-Stream JESD                                    // Descriptions
    //----------------------------------------------------//---------------------------------------
    input  wire               axis_fc_clk,                // AXI-Stream Core clock
    input  wire               axis_fc_rst,                // AXI-Stream Reset (Active-Hign)
    input  wire               axis_fc_ready,              // AXI-Stream target is ready to accept data
    output reg                axis_fc_valid,              // AXI-Stream initiatior nas valid data
    output reg                axis_fc_sop,                // AXI Stream start of packet
    output reg  [J_FCbps-1:0] axis_fc_data                // AXI-Stream initiator data.
);


    //---------------------------------------------------------------------------------------------
    // Parameters
    //---------------------------------------------------------------------------------------------


    //---------------------------------------------------------------------------------------------
    // Local Nets
    //---------------------------------------------------------------------------------------------
    // AXI-Stream Frame Clock Symbol Interface
    wire               axis_fc_s_sop;
    wire               axis_fc_s_ready;
    wire               axis_fc_s_valid;
    wire [        2:0] axis_fc_s_curr;
    wire [        2:0] axis_fc_s_next;
    // AXI-Stream Frame Clock Phases
    wire               axis_fc_ready_w;
    wire               axis_fc_valid_w;
    wire               axis_fc_sop_w;
    wire [J_FCbps-1:0] axis_fc_data_w;
    wire [  A_LAW-1:0] axis_fc_phase_w[J_S-1:0];
    reg  [  A_LAW-1:0] axis_fc_phase_r[J_S-1:0];

    //---------------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //---------------------------------------------------------------------------------------------

    //---------------------------------------------------------------------------------------------
    // Syncnronous Logic
    //---------------------------------------------------------------------------------------------
    genvar i;
    generate for (i = 0; i < J_S; i = i + 1) begin : FC_PHASE
        always @* axis_fc_phase_r[i] = axis_fc_phase_w[i];
    end
    endgenerate

    // A frame stays on the output until axis_fc_ready takes it
    assign axis_fc_ready_w = ~axis_fc_valid | axis_fc_ready;

    always_ff @(posedge axis_fc_clk, posedge axis_fc_rst) begin
        if (axis_fc_rst) begin
            axis_fc_sop   <= 1'b0;
            axis_fc_valid <= 1'b0;
            axis_fc_data  <= {J_FCbps{1'b0}};
        end
        else if (axis_fc_ready_w) begin
            axis_fc_sop   <= axis_fc_sop_w & axis_fc_valid_w;
            axis_fc_valid <= axis_fc_valid_w;
            axis_fc_data  <= axis_fc_data_w;
        end
    end

    //---------------------------------------------------------------------------------------------
    // Module Instances
    //---------------------------------------------------------------------------------------------
    symbol_interface
    #(  //----------------------------------------------//-----------------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-----------------------------------------
        .G_CpC                ( G_CpC                ), // Clocks Per Chip
        .G_CpCW               ( G_CpCW               )) // Clocks Per Chip width in bits
    symbol_interface                                     //-----------------------------------------
    (   //----------------------------------------------//-----------------------------------------
        // AXI-Stream Symbol Globals                    // Direction, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        .axis_sym_clk         ( axis_sym_clk         ), // AXI-Stream Symbol clock
        .axis_sym_rst         ( axis_sym_rst         ), // AXI-Stream Symbol Reset (Active-High)
        //----------------------------------------------//-----------------------------------------
        // Control and Configuration Interface          // Direction, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        .arm                  ( arm                  ), // [I][1] Transmit signal in space.
        .tone_enable          ( tone_enable          ), // [I][1] Enable playback of tones (Carrier Wave no data)
        .tone_select          ( tone_select          ), // [I][2] Which tone are we selecting for playback
        .tone_load            ( tone_load            ), // [I][1] Clock wide pulse indicating valid pre-arm value is valid.
        //----------------------------------------------//-----------------------------------------
        // AXI-Stream Symbol Interface                  // Direction, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        // AXI-Stream In-Phase Code                     //-----------------------------------------
        .axis_sym_i_ena       ( axis_sym_i_ena       ), // [I][1] Enable transmission of I Symbols (P ^ LNAV)
        .axis_sym_i_ready     ( axis_sym_i_ready     ), // [O][1] AXI-Stream target is ready to accept data
        .axis_sym_i_valid     ( axis_sym_i_valid     ), // [I][1] AXI-Stream initiatior has valid data
        .axis_sym_i_sop       ( axis_sym_i_sop       ), // [I][1] AXI-Stream Start of Packet
        .axis_sym_i_data      ( axis_sym_i_data      ), // [I][1] AXI-Stream initiator data.
        // AXI-Stream Quadrature Code                   //-----------------------------------------
        .axis_sym_q_ena       ( axis_sym_q_ena       ), // [I][1] Enable transmission of Q Symbols (C/A ^ LNAV)
        .axis_sym_q_ready     ( axis_sym_q_ready     ), // [O][1] AXI-Stream target is ready to accept data
        .axis_sym_q_valid     ( axis_sym_q_valid     ), // [I][1] AXI-Stream initiatior has valid data
        .axis_sym_q_sop       ( axis_sym_q_sop       ), // [I][1] AXI-Stream Start of Packet
        .axis_sym_q_strobe    ( axis_sym_q_strobe    ), // [I][1] AXI-Stream Strobe (Q is 10th of the rate of I)
        .axis_sym_q_data      ( axis_sym_q_data      ), // [I][1] AXI-Stream initiator data.
        //----------------------------------------------//-----------------------------------------
        // AXI-Stream Symbol Output                     // Direction, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        .axis_fc_clk          ( axis_fc_clk          ), // [I][1] AXI-Stream JESD Frame Clock
        .axis_fc_rst          ( axis_fc_rst          ), // [I][1] AXI-Stream JESD Frame Reset (Active-High)
        .axis_fc_s_sop        ( axis_fc_s_sop        ), // [O][1] AXI-Stream JESD Frame Start of Packet
        .axis_fc_s_ready      ( axis_fc_s_ready      ), // [I][1] AXI-Stream JESD Frame Target is Ready
        .axis_fc_s_valid      ( axis_fc_s_valid      ), // [O][1] AXI-Stream JESD Frame Symbols are Valid
        .axis_fc_s_curr       ( axis_fc_s_curr       ), // [O][3] AXI-Stream JESD Frame Current Symbol
        .axis_fc_s_next       ( axis_fc_s_next       ));// [O][3] AXI-Stream JESD Frame Next Sybmol

    phase_accumulator
    #(  //----------------------------------------------//-----------------------------------------
        // Parameters                                   // Descriptionss
        //----------------------------------------------//-----------------------------------------
        .J_S                  ( J_S                  ), // Number of Samples per JESD Frame Clock
        .A_PAW                ( A_PAW                ), // Phase Accumulator width in bits
        .A_PAS                ( A_PAS                ), // Maximum Phase Accumulator value
        .A_LAW                ( A_LAW                ), // Phase LUT index width in bits
        .A_LAS                ( A_LAS                ), // Maximum LUT value
        .A_PGpWS              ( A_PGpWS              )) // Phase Granularity per Wave Sample
    u_PhaseAccumulator                                  //-----------------------------------------
    (   //----------------------------------------------//-----------------------------------------
        // Glogbal Signals                              // Direciton, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        .axis_fc_clk          ( axis_fc_clk          ), // [I][1] AXI-Stream SerDes Clock
        .axis_fc_rst          ( axis_fc_rst          ), // [I][1] AXI-Stream SerDes Reset (Active-High)
        //----------------------------------------------//-----------------------------------------
        // AXI-Stream Output                            // Direciton, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        .axis_fc_phase        ( axis_fc_phase_w        ));// [O][J_S*D_LAW] AXI-Stream SerDes Sample Indices
    
    wave_mux
    #(  //----------------------------------------------//-----------------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-----------------------------------------
        // JESD Facts                                   //-----------------------------------------
        .J_S                  ( J_S                  ), // Samples per clock
        .J_Np                 ( J_Np                 ), // Sample Width + padding
        .J_FCbps              ( J_FCbps              ), // Bits per JESD Frame Clock
        // GPS Facts                                    //-----------------------------------------
        .G_CpC                ( G_CpC                ), // Clocks Per Chip
        .G_CpCW               ( G_CpCW               ), // Clocks Per Chip width in bits
        .G_WpC                ( G_WpC                ), // GPS Waves Per Chip
        // Digital Facts                                //-----------------------------------------
        .A_SCX                ( A_SCX                ), // Last X Samples for the last part of the current chip
        .A_SCY                ( A_SCY                ), // First Y Samples for the beginning part of the next chip
        .A_PAW                ( A_PAW                ), // Phase Accumulator Width in bits
        .A_PAS                ( A_PAS                ), // Number of Phase Accumulator Steps
        .A_LAW                ( A_LAW                ), // Phase LUT index width in bits
        .A_LAS                ( A_LAS                ), // Number of LUT Accumulaor Steps
        // Waveforms                                    //-----------------------------------------
        .psin_fname           ( psin_fname           ), // + SIN File Name
        .nsin_fname           ( nsin_fname           ), // - SIN File Name
        .pcos_fname           ( pcos_fname           ), // + COS File Name
        .ncos_fname           ( ncos_fname           ), // - COS File Name
        .psin_pcos_fname      ( psin_pcos_fname      ), // + SIN + COS File Name
        .psin_ncos_fname      ( psin_ncos_fname      ), // + SIN - COS File Name
        .nsin_pcos_fname      ( nsin_pcos_fname      ), // - SIN + COS File Name
        .nsin_ncos_fname      ( nsin_ncos_fname      )) // - SIN - COS File Name
    u_WaveMux                                           //-----------------------------------------
    (   //----------------------------------------------//-----------------------------------------
        // Glogbal Signals                              // Direciton, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        .axis_fc_clk          ( axis_fc_clk          ), // [I][1] AXI-Stream SerDes Clock
        .axis_fc_rst          ( axis_fc_rst          ), // [I][1] AXI-Stream SerDes Reset (Active-High)
        .arm                  ( arm                  ), // [I][1] Enable generation of signal
        //----------------------------------------------//-----------------------------------------
        // Symbol Interface                             // Direciton, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        .axis_fc_s_sop        ( axis_fc_s_sop        ), // [I][ 1] AXI-Stream JESD Frame Start of Packet
        .axis_fc_s_ready      ( axis_fc_s_ready      ), // [O][ 1] AXI-Stream JESD Frame Target is Ready
        .axis_fc_s_valid      ( axis_fc_s_valid      ), // [I][ 1] AXI-Stream JESD Frame Symbols are Valid
        .axis_fc_s_next       ( axis_fc_s_next       ), // [I][ 3] AXI-Stream JESD Frame Next Sybmol
        .axis_fc_s_curr       ( axis_fc_s_curr       ), // [I][ 3] AXI-Stream JESD Frame Current Symbol
        //----------------------------------------------//-----------------------------------------
        // Phase Accumulator Interface                  // Direciton, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        .axis_fc_phase        ( axis_fc_phase_r        ), // [I][J_S*D_LAW] AXI-Stream SerDes Sample Indices
        //----------------------------------------------//-----------------------------------------
        // SerDes Interface                             // Direciton, Size & Descriptions
        //----------------------------------------------//-----------------------------------------
        .axis_fc_ready        ( axis_fc_ready_w      ), // [I][ 1] AXI-Stream JESD Frame Target is Ready
        .axis_fc_valid        ( axis_fc_valid_w      ), // [O][ 1] AXI-Stream JESD Frame Symbols are Valid
        .axis_fc_sop          ( axis_fc_sop_w        ), // [O][ 1] AXI-Stream JESD Frame Start of Packet
        .axis_fc_data         ( axis_fc_data_w       ));// [O][J_S*J_Np]

endmodule : non_commensurate_sample_mapper
`default_nettype wire
