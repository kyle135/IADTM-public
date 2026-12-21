// Author: Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// GENERATED from boot_rom.hex by scripts/boot_rom_image.py (make boot_rom_image). Do not edit.
// boot_rom_ahb reads it when SYNTHESIS is defined, as in the ASIC flow (BUG-095).
`timescale 1ns / 1ps
package boot_rom_image_pkg;

    // Word at a word index; words the image does not give are 0 (NOP).
    function automatic logic [31:0] boot_rom_word(input logic [31:0] index);
        case (index)
            32'd0: boot_rom_word = 32'h0BF00009;
            32'd2: boot_rom_word = 32'h8D090044;
            32'd3: boot_rom_word = 32'h31290001;
            32'd4: boot_rom_word = 32'h1120FFFD;
            32'd6: boot_rom_word = 32'hAD040040;
            32'd7: boot_rom_word = 32'h03E00008;
            32'd9: boot_rom_word = 32'h3C081000;
            32'd10: boot_rom_word = 32'h3C108000;
            32'd11: boot_rom_word = 32'h24040049;
            32'd12: boot_rom_word = 32'h0FF00002;
            32'd14: boot_rom_word = 32'h24040041;
            32'd15: boot_rom_word = 32'h0FF00002;
            32'd17: boot_rom_word = 32'h24040044;
            32'd18: boot_rom_word = 32'h0FF00002;
            32'd20: boot_rom_word = 32'h24040054;
            32'd21: boot_rom_word = 32'h0FF00002;
            32'd23: boot_rom_word = 32'h2404004D;
            32'd24: boot_rom_word = 32'h0FF00002;
            32'd26: boot_rom_word = 32'h24040020;
            32'd27: boot_rom_word = 32'h0FF00002;
            32'd29: boot_rom_word = 32'h24040076;
            32'd30: boot_rom_word = 32'h0FF00002;
            32'd32: boot_rom_word = 32'h24040030;
            32'd33: boot_rom_word = 32'h0FF00002;
            32'd35: boot_rom_word = 32'h2404002E;
            32'd36: boot_rom_word = 32'h0FF00002;
            32'd38: boot_rom_word = 32'h24040031;
            32'd39: boot_rom_word = 32'h0FF00002;
            32'd41: boot_rom_word = 32'h24040030;
            32'd42: boot_rom_word = 32'h0FF00002;
            32'd44: boot_rom_word = 32'h2404000D;
            32'd45: boot_rom_word = 32'h0FF00002;
            32'd47: boot_rom_word = 32'h2404000A;
            32'd48: boot_rom_word = 32'h0FF00002;
            32'd50: boot_rom_word = 32'h3C0A5A5A;
            32'd51: boot_rom_word = 32'h354A5A5A;
            32'd52: boot_rom_word = 32'hAE0A0000;
            32'd53: boot_rom_word = 32'h8E0B0000;
            32'd54: boot_rom_word = 32'h154B001B;
            32'd56: boot_rom_word = 32'h24040044;
            32'd57: boot_rom_word = 32'h0FF00002;
            32'd59: boot_rom_word = 32'h24040044;
            32'd60: boot_rom_word = 32'h0FF00002;
            32'd62: boot_rom_word = 32'h24040052;
            32'd63: boot_rom_word = 32'h0FF00002;
            32'd65: boot_rom_word = 32'h24040020;
            32'd66: boot_rom_word = 32'h0FF00002;
            32'd68: boot_rom_word = 32'h2404004F;
            32'd69: boot_rom_word = 32'h0FF00002;
            32'd71: boot_rom_word = 32'h2404004B;
            32'd72: boot_rom_word = 32'h0FF00002;
            32'd74: boot_rom_word = 32'h2404000D;
            32'd75: boot_rom_word = 32'h0FF00002;
            32'd77: boot_rom_word = 32'h2404000A;
            32'd78: boot_rom_word = 32'h0FF00002;
            32'd80: boot_rom_word = 32'h1000FFFF;
            32'd82: boot_rom_word = 32'h24040044;
            32'd83: boot_rom_word = 32'h0FF00002;
            32'd85: boot_rom_word = 32'h24040044;
            32'd86: boot_rom_word = 32'h0FF00002;
            32'd88: boot_rom_word = 32'h24040052;
            32'd89: boot_rom_word = 32'h0FF00002;
            32'd91: boot_rom_word = 32'h24040020;
            32'd92: boot_rom_word = 32'h0FF00002;
            32'd94: boot_rom_word = 32'h24040046;
            32'd95: boot_rom_word = 32'h0FF00002;
            32'd97: boot_rom_word = 32'h24040041;
            32'd98: boot_rom_word = 32'h0FF00002;
            32'd100: boot_rom_word = 32'h24040049;
            32'd101: boot_rom_word = 32'h0FF00002;
            32'd103: boot_rom_word = 32'h2404004C;
            32'd104: boot_rom_word = 32'h0FF00002;
            32'd106: boot_rom_word = 32'h2404000D;
            32'd107: boot_rom_word = 32'h0FF00002;
            32'd109: boot_rom_word = 32'h2404000A;
            32'd110: boot_rom_word = 32'h0FF00002;
            32'd112: boot_rom_word = 32'h1000FFFF;
            default: boot_rom_word = 32'h0000_0000;
        endcase
    endfunction

endpackage : boot_rom_image_pkg
