// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  md_map_ref.svh -- reference decode of the Mega Drive 68000 memory map, for the md
//  benches. Written from the README's memory map table with plain address comparisons,
//  independent of md_cpu_map's bit slicing. Included inside each bench module, so it
//  has no include guard (the benches share one compilation unit).
//---------------------------------------------------------------------------------------

    // Region codes (md_cpu_map's o_region)
    localparam int R_IDLE = 0, R_CART = 1, R_Z80 = 2, R_IO = 3, R_CTRL = 4, R_TIME = 5,
                   R_VDP = 6, R_WRAM = 7, R_NONE = 8, R_IACK = 9, R_EXP = 10;
    localparam int NREG = 11;
    localparam string RNAME [NREG] = '{"idle", "CART", "Z80", "IO", "CTRL", "TIME", "VDP",
                                       "WRAM", "NONE", "IACK", "EXP"};

    typedef struct {
        int          region;                    // Region code
        logic [ 4:0] sel;                       // md_cpu_map o_dev_sel
        logic [15:1] dadr;                      // md_cpu_map o_dev_adr (device regions)
        int          off;                       // Byte offset in the cartridge or work RAM
        bit          mirror;                    // Outside the region's first copy
    } exp_t;

    // The behavioral cartridge's contents (md_rom_model), by word index.
    function automatic logic [15:0] pattern(input logic [31:0] w);
        pattern = w[15:0] ^ {w[20:16], 11'h000};
    endfunction

    // What the bench's stand-in devices answer: a tag and the low 12 bits of the word
    // offset the map gave them.
    function automatic logic [15:0] stub_dat(input int region, input logic [15:1] dadr);
        case (region)
            R_Z80:   stub_dat = {4'hA, dadr[12:1]};
            R_IO:    stub_dat = {4'h1, dadr[12:1]};
            R_CTRL:  stub_dat = {4'h2, dadr[12:1]};
            R_TIME:  stub_dat = {4'h3, dadr[12:1]};
            R_VDP:   stub_dat = {4'hC, dadr[12:1]};
            default: stub_dat = 16'hFFFF;
        endcase
    endfunction

    // The expansion port's ranges, taken only while their enables are high.
    function automatic bit ref_exp(input int a, input bit mem_en, input bit reg_en);
        a = a & 'hFFFFFF;
        return (mem_en && a >= 'h800000 && a < 'hA00000) || (reg_en && a >= 'hA15100 && a < 'hA15400);
    endfunction

    // a: byte address, with no adapter on the expansion port.
    function automatic exp_t ref_decode(input int a);
        exp_t e;
        e.sel = '0; e.dadr = '0; e.off = 0; e.mirror = 0;
        a = a & 'hFFFFFE;
        if (a < 'h400000) begin
            e.region = R_CART; e.off = a;
        end else if (a >= 'hA00000 && a < 'hA10000) begin
            e.region = R_Z80; e.sel = 5'b00001; e.dadr = 15'((a - 'hA00000) >> 1);
        end else if (a >= 'hA10000 && a < 'hA10020) begin
            e.region = R_IO; e.sel = 5'b00010; e.dadr = 15'((a - 'hA10000) >> 1);
        end else if (a >= 'hA11000 && a < 'hA11300) begin
            // Three registers, $100 bytes apart, each mirrored through its $100 bytes.
            e.region = R_CTRL; e.sel = 5'b00100; e.dadr = 15'((a - 'hA11000) / 'h100);
            e.mirror = ((a % 'h100) >= 2);
        end else if (a >= 'hA13000 && a < 'hA13100) begin
            e.region = R_TIME; e.sel = 5'b01000; e.dadr = 15'((a - 'hA13000) >> 1);
        end else if (a >= 'hC00000 && a < 'hC00020) begin
            e.region = R_VDP; e.sel = 5'b10000; e.dadr = 15'((a - 'hC00000) >> 1);
        end else if (a >= 'hE00000) begin
            e.region = R_WRAM; e.off = (a - 'hE00000) % 'h10000; e.mirror = (a < 'hFF0000);
        end else begin
            e.region = R_NONE;
        end
        return e;
    endfunction
