// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  ng_map_ref.svh -- reference decode of the Neo Geo 68000 memory map, for the ng
//  benches. Written from the README's memory map table with plain address comparisons,
//  independent of ng_cpu_map's bit slicing. Included inside each bench module, so it
//  has no include guard (the benches share one compilation unit).
//---------------------------------------------------------------------------------------

    // Region codes (ng_cpu_map's o_region)
    localparam int R_IDLE = 0, R_PROM = 1, R_VEC = 2, R_WRAM = 3, R_PWIN = 4, R_IO = 5,
                   R_SYS = 6, R_LSPC = 7, R_PAL = 8, R_MCARD = 9, R_SROM = 10,
                   R_NONE = 11, R_IACK = 12;
    localparam int NREG = 13;
    localparam string RNAME [NREG] = '{"idle", "PROM", "VEC", "WRAM", "PWIN", "IO", "SYS",
                                       "LSPC", "PAL", "MCARD", "SROM", "NONE", "IACK"};

    typedef struct {
        int          region;                    // Region code
        int          waits;                     // Wait states (whole CPU clocks)
        logic [ 4:0] sel;                       // ng_cpu_map o_dev_sel
        logic [21:1] dadr;                      // ng_cpu_map o_dev_adr (device regions)
        int          off;                       // Byte offset in the P ROM, system ROM or RAM
        bit          mirror;                    // Outside the region's first copy
    } exp_t;

    // The behavioral P ROM's contents (ng_rom_model with PATTERN = 1), by word index.
    function automatic logic [15:0] pattern(input logic [31:0] w);
        pattern = w[15:0] ^ {w[19:16], 12'h000};
    endfunction

    // What the bench's stand-in devices answer: a tag (the region's address nibble)
    // and the low 12 bits of the offset the map gave them.
    function automatic logic [15:0] stub_dat(input int region, input logic [21:1] dadr);
        case (region)
            R_IO:    stub_dat = {4'h3, dadr[12:1]};
            R_SYS:   stub_dat = {4'hA, dadr[12:1]};
            R_LSPC:  stub_dat = {4'hC, dadr[12:1]};
            R_PAL:   stub_dat = {4'h4, dadr[12:1]};
            R_MCARD: stub_dat = {4'h8, dadr[12:1]};
            default: stub_dat = 16'hFFFF;
        endcase
    endfunction

    // What ng_io answers in $300000-$39FFFF (Gate 2), from the byte offset in that range
    // with plain comparisons: each register mirrored through its 128 KiB.
    function automatic logic [15:0] ref_io_dat(input logic [21:1] dadr, input logic [7:0] p1_n,
                                               input logic [7:0] p2_n, input logic [1:0] start_n,
                                               input logic [1:0] select_n,
                                               input logic [7:0] status_a,
                                               input logic [7:0] reply);
        int a;
        a = int'(dadr) * 2;
        if (a < 'h20000)      ref_io_dat = {p1_n, 8'hFF};
        else if (a < 'h40000) ref_io_dat = {reply, status_a};
        else if (a < 'h60000) ref_io_dat = {p2_n, 8'hFF};
        else if (a < 'h80000) ref_io_dat = 16'hFFFF;
        else                  ref_io_dat = {4'b0111, select_n[1], start_n[1], select_n[0],
                                            start_n[0], 8'hFF};
    endfunction

    // a: byte address. bv: vector latch (1 = BIOS vectors).
    function automatic exp_t ref_decode(input int a, input bit bv, input bit romwait,
                                        input logic [1:0] pwait);
        exp_t e;
        e.sel = '0; e.dadr = '0; e.off = 0; e.mirror = 0; e.waits = 0;
        a = a & 'hFFFFFE;
        if (a < 'h100000) begin
            if (bv && a < 'h80) begin
                e.region = R_VEC; e.off = a;
            end else begin
                e.region = R_PROM; e.waits = romwait; e.off = a;
            end
        end else if (a < 'h200000) begin
            e.region = R_WRAM; e.off = (a - 'h100000) % 'h10000; e.mirror = (a >= 'h110000);
        end else if (a < 'h300000) begin
            e.region = R_PWIN; e.waits = pwait; e.off = 'h100000 + (a - 'h200000);
        end else if (a < 'h3A0000) begin
            e.region = R_IO; e.sel = 5'b00001; e.dadr = 21'((a - 'h300000) >> 1);
        end else if (a >= 'h3A0000 && a <= 'h3A001F) begin
            e.region = R_SYS; e.sel = 5'b00010; e.dadr = 21'((a - 'h3A0000) >> 1);
        end else if (a >= 'h3C0000 && a <= 'h3C000F) begin
            e.region = R_LSPC; e.sel = 5'b00100; e.dadr = 21'((a - 'h3C0000) >> 1);
        end else if (a < 'h400000) begin
            e.region = R_NONE;
        end else if (a < 'h800000) begin
            e.region = R_PAL; e.sel = 5'b01000; e.dadr = 21'(((a - 'h400000) % 'h2000) >> 1);
            e.mirror = (a >= 'h402000);
        end else if (a < 'hC00000) begin
            e.region = R_MCARD; e.waits = 2; e.sel = 5'b10000;
            e.dadr = 21'((a - 'h800000) >> 1);
        end else if (a < 'hD00000) begin
            e.region = R_SROM; e.off = (a - 'hC00000) % 'h20000; e.mirror = (a >= 'hC20000);
        end else begin
            e.region = R_NONE;
        end
        return e;
    endfunction

