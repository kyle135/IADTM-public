// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_cart_map at addresses picked from the LoROM and HiROM layouts, each with the answer written
// out by hand: where a ROM or SRAM byte is, what is not cartridge at all (WRAM banks $7E/$7F, but
// not $FE/$FF), the $80 mirror, the lower-half ROM mirror of large LoROMs, and the size masks.
module snes_cart_map_tb;
    logic [23:0] adr;
    logic hirom;
    logic [21:0] rom_mask;
    logic sram_en;
    logic [16:0] sram_mask;
    wire rom_sel, sram_sel;
    wire [21:0] rom_adr;
    wire [16:0] sram_adr;
    int errors = 0, checks = 0;

    snes_cart_map dut (
        .i_adr(adr), .i_hirom(hirom), .i_rom_mask(rom_mask), .i_sram_en(sram_en), .i_sram_mask(sram_mask),
        .o_rom_sel(rom_sel), .o_rom_adr(rom_adr), .o_sram_sel(sram_sel), .o_sram_adr(sram_adr)
    );

    // kind: "rom", "sram" or "none"
    task automatic at(input logic [23:0] a, input string kind, input int where);
        adr = a;
        #1;
        checks++;
        if (kind == "rom" && !(rom_sel && !sram_sel && rom_adr == 22'(where)) ||
            kind == "sram" && !(sram_sel && !rom_sel && sram_adr == 17'(where)) ||
            kind == "none" && (rom_sel || sram_sel)) begin
            errors++;
            $display("FAIL %s $%06x: want %s %06x, got rom %0d %06x sram %0d %05x", hirom ? "HiROM" : "LoROM",
                     a, kind, where, rom_sel, rom_adr, sram_sel, sram_adr);
        end
    endtask

    initial begin
        // LoROM, 4 MB, 32 KB SRAM
        hirom = 1'b0; rom_mask = 22'h3FFFFF; sram_en = 1'b1; sram_mask = 17'h07FFF;
        at(24'h008000, "rom", 24'h000000);
        at(24'h00FFFF, "rom", 24'h007FFF);
        at(24'h018000, "rom", 24'h008000);
        at(24'h808000, "rom", 24'h000000);          // $80 mirror
        at(24'h3FFFFF, "rom", 24'h1FFFFF);
        at(24'h408000, "rom", 24'h200000);
        at(24'h400000, "rom", 24'h200000);          // Lower half of $40-$6F: same byte
        at(24'h6F7FFF, "rom", 24'h37FFFF);
        at(24'h7D8000, "rom", 24'h3E8000);
        at(24'hFE8000, "rom", 24'h3F0000);          // $FE and $FF are ROM, not WRAM
        at(24'hFFFFFF, "rom", 24'h3FFFFF);
        at(24'h7E8000, "none", 0);                  // WRAM
        at(24'h7F0000, "none", 0);
        at(24'h700000, "sram", 24'h00000);
        at(24'h707FFF, "sram", 24'h07FFF);
        at(24'h710000, "sram", 24'h00000);          // 32 KB repeats through the banks
        at(24'hF00123, "sram", 24'h00123);
        at(24'hFE0010, "sram", 24'h00010);
        at(24'hFF7FFF, "sram", 24'h07FFF);
        at(24'h006000, "none", 0);                  // Bank 0 below $8000: not LoROM cartridge
        // A 512 KB LoROM repeats every 16 banks
        rom_mask = 22'h07FFFF;
        at(24'h108000, "rom", 24'h000000);
        at(24'h8FFFFF, "rom", 24'h07FFFF);
        // No SRAM: $70-$7D lower halves are nothing
        sram_en = 1'b0;
        at(24'h700000, "none", 0);

        // HiROM, 4 MB, 8 KB SRAM
        hirom = 1'b1; rom_mask = 22'h3FFFFF; sram_en = 1'b1; sram_mask = 17'h01FFF;
        at(24'hC00000, "rom", 24'h000000);
        at(24'hC0FFFF, "rom", 24'h00FFFF);
        at(24'hFFFFFF, "rom", 24'h3FFFFF);          // $FF is ROM
        at(24'hFE1234, "rom", 24'h3E1234);
        at(24'h400000, "rom", 24'h000000);
        at(24'h7D8000, "rom", 24'h3D8000);
        at(24'h008000, "rom", 24'h008000);          // Upper half of $00-$3F
        at(24'h3FFFFF, "rom", 24'h3FFFFF);
        at(24'h80FFFF, "rom", 24'h00FFFF);
        at(24'h7E0000, "none", 0);
        at(24'h7FFFFF, "none", 0);
        at(24'h007000, "none", 0);                  // $00-$1F:$6000-$7FFF: not SRAM
        at(24'h206000, "sram", 24'h00000);
        at(24'h207FFF, "sram", 24'h01FFF);
        at(24'h216000, "sram", 24'h00000);          // 8 KB repeats in each bank
        at(24'hA06123, "sram", 24'h00123);
        at(24'hBF7FFF, "sram", 24'h01FFF);
        at(24'h205FFF, "none", 0);
        // 32 KB of HiROM SRAM spans four banks
        sram_mask = 17'h07FFF;
        at(24'h216000, "sram", 24'h02000);
        at(24'h237FFF, "sram", 24'h07FFF);
        at(24'h246000, "sram", 24'h00000);
        // A 1 MB HiROM repeats every 16 banks
        rom_mask = 22'h0FFFFF;
        at(24'hD00000, "rom", 24'h000000);
        at(24'h1F8000, "rom", 24'h0F8000);

        if (errors != 0) $fatal(1, "snes_cart_map_tb: %0d of %0d checks failed", errors, checks);
        $display("PASS snes_cart_map_tb: %0d checks", checks);
        $finish;
    end
endmodule
`default_nettype wire
