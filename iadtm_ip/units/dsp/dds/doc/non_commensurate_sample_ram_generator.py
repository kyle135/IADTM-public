# Author: Kyle D. Gilsdorf
# JESD Line Rate
from math import ceil, cos, pi, sin
import math

import numpy as np
from matplotlib import pyplot as plt 

#--------------------------------------------------------------------------------------------------
# JESD Facts
#--------------------------------------------------------------------------------------------------
J_LR: int = 15000000000
# 8B10B Encoding Overhead
J_E8B10B: float = 1.25
# Number of converters
J_M : int = 1
# Samples per clock
J_S : int = 16
# Sample Width
J_N: int = 16
# Tags + Padding
J_TP: int = 0
# Sample Width + padding
J_Np : int = J_N + J_TP
# Number of JESD Lanes
J_L : int = 8
# Bits Per Frame/Serdes Clock
J_FCbps : int = J_Np * J_S
# 8B10B Encoded Bits Per Frame Clock
J_EPBC : float = J_FCbps * J_E8B10B
# JESD/SerDes Frame Clock
J_FC : float = J_LR / ((J_M * J_S * J_Np * J_E8B10B) / 8)
# Samples Per Second
J_SPS : float = J_FC * J_S

#--------------------------------------------------------------------------------------------------
# GPS Facts
#--------------------------------------------------------------------------------------------------
# Chip Rate
# G_CR : float = 1
G_CR : float = 10230000
# P-Code LFSR Width
G_PW : int = 12
# C/A-Code LFSR Width
G_CW : int = 10
# Carrier Wave Frequency (WPS)
# G_Wps : float = 375000000
G_Wps : float = 1575420000
# G_Wps : float = 1227600000
# GPS Samples Per Wave
G_SpW : float = J_SPS / G_Wps
# GPS Waves Per Chip
G_WpC : int = int(G_Wps / G_CR)
# GPS Clocks Per Chip
G_CpC : float = G_SpW * float(G_WpC) / J_S
# GPS Clock counter width in bits
G_CpCW : int = math.ceil(math.log2(G_CpC))

#--------------------------------------------------------------------------------------------------
# Analog Facts 
#--------------------------------------------------------------------------------------------------
# Amplitude
A_A : float = pow(2, J_N-1)-1
# Full Scale Amplitude
A_FSA : float = pow(2, J_N)-1
# Phase Accumulator width in bits
A_M : int = 48
# Code Phase Granularity
A_CPG : float = 1.0 / (2**A_M)
# Desiered Chip Rate
A_FC : float = G_CR
# Base Band Sample Rate
A_Fbb : float = G_Wps
# Phase Per Sample
A_PpS : float = 1.0 / G_SpW

#--------------------------------------------------------------------------------------------------
# Digital Facts
#--------------------------------------------------------------------------------------------------
# Phase Accumulator Width
A_PAW   : int = A_M
A_PAS   : int = int(2.0**(A_PAW))
A_LAW   : int = 12
A_LAS   : int = int(2.0**(A_LAW))
# Phase Granularity per Accum step
A_PGpAS : float = 1.0 / A_PAS
# Phase Granularity per LUT LSb step
A_PGpLS : float = 1.0 / A_LAS
# Phase Granularity per Wave Sample
A_PGpWS : int =  int(A_PpS / A_PGpAS)

A_SCX : int = int(math.floor(J_S * (G_CpC - math.floor(G_CpC))))
A_SCY : int = int(J_S - A_SCX)

def zero_extend_hex(value: str) -> str:
    modified_value : str = ""
    if   (len(value)) == 1: modified_value = '000' + value
    elif (len(value)) == 2: modified_value = '00' + value
    elif (len(value)) == 3: modified_value = '0' + value
    else:                   modified_value = value
    return modified_value

## Converting signed integers to hex
def signed_to_hex(value, bits=32):
    ## Mask to handle signed representation
    mask = (1 << bits) - 1
    if value < 0:
        value = (1 << bits) + value
    return hex(value & mask)

if __name__ == "__main__":
    # Local Variables
    h_psin : list[str] = []
    h_nsin : list[str] = []
    h_pcos : list[str] = []
    h_ncos : list[str] = []
    h_psin_pcos : list[str] = []
    h_psin_ncos : list[str] = []
    h_nsin_pcos : list[str] = []
    h_nsin_ncos : list[str] = []
    # Display Calculations


    f_pkg = open("../hdl/NonCommensurateSampleMapperHDL_pkg.sv", "w")
    f_pkg.write(f"package NonCommensurateSampleMapperHDL_pkg;\n")
    f_pkg.write(f"    \n")
    f_pkg.write(f"    //---------------------------------------------------------------------------------------------\n")
    f_pkg.write(f"    // Type definitions\n")
    f_pkg.write(f"    //---------------------------------------------------------------------------------------------\n")
    f_pkg.write(f"    typedef byte     signed   int8_t;\n")
    f_pkg.write(f"    typedef shortint signed   int16_t;\n")
    f_pkg.write(f"    typedef int      signed   int32_t;\n")
    f_pkg.write(f"    typedef longint  signed   int64_t;\n")
    f_pkg.write(f"    \n")
    f_pkg.write(f"    typedef byte     unsigned uint8_t;\n")
    f_pkg.write(f"    typedef shortint unsigned uint16_t;\n")
    f_pkg.write(f"    typedef int      unsigned uint32_t;\n")
    f_pkg.write(f"    typedef longint  unsigned uint64_t;\n")
    f_pkg.write(f"    \n")
    f_pkg.write(f"    //---------------------------------------------------------------------------------------------\n")
    f_pkg.write(f"    // Parameters\n")
    f_pkg.write(f"    //---------------------------------------------------------------------------------------------\n")
    f_pkg.write(f"    // JESD Facts                //----------------------------------------------------------------\n")
    f_pkg.write(f"    localparam real     J_E8B10B  = {J_E8B10B}; //  8B10B Encoding Overhead\n")
    f_pkg.write(f"    localparam uint64_t J_LR      = 64'd{J_LR}; // Line Rate (Data + 8b10b)\n")
    f_pkg.write(f"    localparam uint32_t J_M       = 32'd{J_M}; // Number of Converters\n")
    f_pkg.write(f"    localparam uint32_t J_S       = 32'd{J_S}; // Samples Per Clock\n")
    f_pkg.write(f"    localparam uint32_t J_N       = 32'd{J_N}; // Sample Width\n")
    f_pkg.write(f"    localparam uint32_t J_TP      = 32'd{J_TP}; // Tags + Padding\n")
    f_pkg.write(f"    localparam uint32_t J_Np      = 32'd{J_Np}; // Sample Width + Padding\n")
    f_pkg.write(f"    localparam uint32_t J_L       = 32'd{J_L}; // Number of Lanes\n")
    f_pkg.write(f"    localparam real     J_EPBC    = {J_EPBC}; // 8B10B Encoded Bits Per Frame Clock\n")
    f_pkg.write(f"    localparam real     J_FC      = {J_FC}; // Frame Clock\n")
    f_pkg.write(f"    localparam real     J_SPS     = {J_SPS}; // Samples Per Second\n")
    f_pkg.write(f"    localparam uint32_t J_FCbps   = 32'd{J_FCbps}; // Frame Clock Bits Per Second\n")
    f_pkg.write(f"    // GPS Facts                 //----------------------------------------------------------------\n")
    f_pkg.write(f"    localparam uint32_t G_CR      = 32'd{G_CR}; // Chip Rate\n")
    f_pkg.write(f"    localparam uint32_t G_PW      = 32'd{G_PW}; // P-Code LFSR Width\n")
    f_pkg.write(f"    localparam uint32_t G_CW      = 32'd{G_CW}; // C/A-Code LFSR Width\n")
    f_pkg.write(f"    localparam real     G_Wps     = {G_Wps}; // Carrier Wave Frequency\n")
    f_pkg.write(f"    localparam int      G_WpC     = {G_WpC}; // Waves Per Chip\n")
    f_pkg.write(f"    localparam real     G_SpW     = {G_SpW}; // Samples Per Wave\n")
    f_pkg.write(f"    localparam real     G_CpC     = {G_CpC}; // Clocks Per Chip\n")
    f_pkg.write(f"    localparam uint32_t G_CpCW    = 32'd{G_CpCW}; // Clock counter width in bits.\n")
    f_pkg.write(f"    // Analog/DSP Facts          //----------------------------------------------------------------\n")
    f_pkg.write(f"    localparam uint32_t A_M       = 32'd{A_M}; // Phase Accumulator width in bits\n")
    f_pkg.write(f"    localparam uint32_t A_A       = 32'd{A_A}; // Amplitude\n")
    f_pkg.write(f"    localparam uint32_t A_FSA     = 32'd{A_FSA}; // Full Scale Amplitude\n")
    f_pkg.write(f"    localparam uint32_t A_PAW     = 32'd{A_PAW}; // Phase Accumulator width in bits\n")
    f_pkg.write(f"    localparam uint64_t A_PAS     = 64'd{A_PAS}; //\n")
    f_pkg.write(f"    localparam uint32_t A_LAW     = 32'd{A_LAW}; // Phase LUT index width in bits\n")
    f_pkg.write(f"    localparam uint32_t A_LAS     = 32'd{A_LAS}; //\n")  
    f_pkg.write(f"    localparam uint64_t A_Fbb     = 64'd{A_Fbb}; // Base Band Sample Rate\n")
    f_pkg.write(f"    localparam real     A_PpS     = {A_PpS:.6f}; // Phase Per Sample\n")
    f_pkg.write(f"    localparam real     A_PGpAS   = {A_PGpAS:.16f}; // Phase Granularity per Accum step\n")
    f_pkg.write(f"    localparam real     A_PGpLS   = {A_PGpLS:.6f}; // Phase Granularity per LUT step\n")
    f_pkg.write(f"    localparam uint64_t A_PGpWS   = 64'd{A_PGpWS}; // Phase Granularity per Wave Sample\n")
    f_pkg.write(f"    localparam uint32_t A_SCX     = 32'd{A_SCX}; // Last Chip Cycle Current Samples\n")
    f_pkg.write(f"    localparam uint32_t A_SCY     = 32'd{A_SCY}; // Last Chip Cycle Next Samples\n")
    f_pkg.write(f"    \n")
    f_pkg.write(f"endpackage : NonCommensurateSampleMapperHDL_pkg\n")
    f_pkg.close()
    # Generate the x values
    x = 2*pi * np.arange(0, 2**A_LAW, 1)/(2**A_LAW)
    # Fudge Factor
    FF: float = 0.7071
    a_psin      = A_A *      np.sin(x)
    a_pcos      = A_A *      np.cos(x)
    a_nsin      = A_A * -1 * np.sin(x)
    a_ncos      = A_A * -1 * np.cos(x)
    a_psin_pcos = FF * (a_psin + a_pcos)
    a_psin_ncos = FF * (a_psin + a_ncos)
    a_nsin_pcos = FF * (a_nsin + a_pcos)
    a_nsin_ncos = FF * (a_nsin + a_ncos)

    # print(f"[+SIN +COS MAX] {np.max(a_psin_pcos):6.0f} [+SIN +COS MIN] {np.min(a_psin_pcos):6.0f}")
    # print(f"[+SIN -COS MAX] {np.max(a_psin_ncos):6.0f} [+SIN -COS MIN] {np.min(a_psin_ncos):6.0f}")
    # print(f"[-SIN +COS MAX] {np.max(a_nsin_pcos):6.0f} [-SIN +COS MIN] {np.min(a_nsin_pcos):6.0f}")
    # print(f"[-SIN -COS MAX] {np.max(a_nsin_ncos):6.0f} [-SIN -COS MIN] {np.min(a_nsin_ncos):6.0f}")

    # Put these values into HEX Format
    for i in range(0, 2**A_LAW):
        h_psin.append(zero_extend_hex(signed_to_hex(round(a_psin[i]),16).replace('0x','')))
        h_pcos.append(zero_extend_hex(signed_to_hex(round(a_pcos[i]),16).replace('0x','')))
        h_nsin.append(zero_extend_hex(signed_to_hex(round(a_nsin[i]),16).replace('0x','')))
        h_ncos.append(zero_extend_hex(signed_to_hex(round(a_ncos[i]),16).replace('0x','')))
        h_psin_pcos.append(zero_extend_hex(signed_to_hex(round(a_psin_pcos[i]),16).replace('0x','')))
        h_nsin_pcos.append(zero_extend_hex(signed_to_hex(round(a_nsin_pcos[i]),16).replace('0x','')))
        h_psin_ncos.append(zero_extend_hex(signed_to_hex(round(a_psin_ncos[i]),16).replace('0x','')))
        h_nsin_ncos.append(zero_extend_hex(signed_to_hex(round(a_nsin_ncos[i]),16).replace('0x','')))

    # Write these into Verilog files.
    f_psin = open('../inc/psin.vh', 'w')
    f_pcos = open('../inc/pcos.vh', 'w')
    f_nsin = open('../inc/nsin.vh', 'w')
    f_ncos = open('../inc/ncos.vh', 'w')
    f_psin_pcos = open('../inc/psin_pcos.vh', 'w')
    f_psin_ncos = open('../inc/psin_ncos.vh', 'w')
    f_nsin_pcos = open('../inc/nsin_pcos.vh', 'w')
    f_nsin_ncos = open('../inc/nsin_ncos.vh', 'w')

    for i in range(0, 2**A_LAW):
        f_psin.write(f"{h_psin[i]}\n")
        f_pcos.write(f"{h_pcos[i]}\n")
        f_nsin.write(f"{h_nsin[i]}\n")
        f_ncos.write(f"{h_ncos[i]}\n")
        f_psin_pcos.write(f"{h_psin_pcos[i]}\n")
        f_psin_ncos.write(f"{h_psin_ncos[i]}\n")
        f_nsin_pcos.write(f"{h_nsin_pcos[i]}\n")
        f_nsin_ncos.write(f"{h_nsin_ncos[i]}\n")

