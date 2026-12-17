// Author: Kyle D. Gilsdorf
package NonCommensurateSampleMapperHDL_pkg;
    
    //---------------------------------------------------------------------------------------------
    // Type definitions
    //---------------------------------------------------------------------------------------------
    typedef byte     signed   int8_t;
    typedef shortint signed   int16_t;
    typedef int      signed   int32_t;
    typedef longint  signed   int64_t;
    
    typedef byte     unsigned uint8_t;
    typedef shortint unsigned uint16_t;
    typedef int      unsigned uint32_t;
    typedef longint  unsigned uint64_t;
    
    //---------------------------------------------------------------------------------------------
    // Parameters
    //---------------------------------------------------------------------------------------------
    // JESD Facts                 //---------------------------------------------------------------
    localparam real     J_E8B10B  = 1.25; //  8B10B Encoding Overhead
    localparam uint64_t J_LR      = 64'd15000000000; // Line Rate (Data + 8b10b)
    localparam uint32_t J_M       = 32'd1; // Number of Converters
    localparam uint32_t J_S       = 32'd16; // Samples Per Clock
    localparam uint32_t J_N       = 32'd16; // Sample Width
    localparam uint32_t J_TP      = 32'd0; // Tags + Padding
    localparam uint32_t J_Np      = 32'd16; // Sample Width + Padding
    localparam uint32_t J_L       = 32'd8; // Number of Lanes
    localparam real     J_EPBC    = 320.0; // 8B10B Encoded Bits Per Frame Clock
    localparam real     J_FC      = 375000000.0; // Frame Clock
    localparam real     J_SPS     = 6000000000.0; // Samples Per Second
    localparam uint32_t J_FCbps   = 32'd256; // Frame Clock Bits Per Second
    // GPS Facts                  //---------------------------------------------------------------
    localparam uint32_t G_CR      = 32'd10230000; // Chip Rate
    localparam uint32_t G_PW      = 32'd12; // P-Code LFSR Width
    localparam uint32_t G_CW      = 32'd10; // C/A-Code LFSR Width
    localparam real     G_Wps     = 1575420000; // Carrier Wave Frequency
    localparam uint32_t G_WpC     = 154; // Waves Per Chip
    localparam real     G_SpW     = 3.808508207335187; // Samples Per Wave
    localparam real     G_CpC     = 36.65689149560117; // Clocks Per Chip
    localparam uint32_t G_CpCW    = 32'd6; // Clock counter width in bits.
    // Analog/DSP Facts           //---------------------------------------------------------------
    localparam uint32_t A_M       = 32'd48; // Phase Accumulator width in bits
    localparam uint32_t A_A       = 32'd32767; // Amplitude
    localparam uint32_t A_FSA     = 32'd65535; // Full Scale Amplitude
    localparam uint32_t A_PAW     = 32'd48; // Phase Accumulator width in bits
    localparam uint64_t A_PAS     = 64'd281474976710656; //
    localparam uint32_t A_LAW     = 32'd12; // Phase LUT index width in bits
    localparam uint32_t A_LAS     = 32'd4096; //
    localparam uint64_t A_Fbb     = 64'd1575420000; // Base Band Sample Rate
    localparam real     A_PpS     = 0.262570; // Phase Per Sample
    localparam real     A_PGpAS   = 0.0000000000000036; // Phase Granularity per Accum step
    localparam real     A_PGpLS   = 0.000244; // Phase Granularity per LUT step
    localparam uint64_t A_PGpWS   = 64'd73906884634916; // Phase Granularity per Wave Sample
    localparam uint32_t A_SCX     = 32'd10; // Last Chip Cycle Current Samples
    localparam uint32_t A_SCY     = 32'd6; // Last Chip Cycle Next Samples
    
endpackage : NonCommensurateSampleMapperHDL_pkg