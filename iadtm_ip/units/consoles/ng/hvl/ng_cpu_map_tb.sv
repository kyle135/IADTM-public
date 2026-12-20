// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_cpu_map. It drives 68000 bus cycles state by state
//  (one clock per bus state: FC and address in S0-S1, /AS from S2, write data from S3,
//  write strobes from S4, read data sampled at the end of S6) and compares every cycle
//  with a reference decode written from the memory map table with plain address
//  comparisons, independent of the RTL's bit slicing. Every cycle checks:
//    region code, device select, device offset, ROM and RAM word address, read data
//    through the mux, /DTACK in exactly the state 2 + 2 x waits after /AS, one strobe
//    pulse of the right kind, byte enables, and the data-bus drive.
//  Named checks:
//    map_reset        the vector latch comes out of reset on (BIOS vectors)
//    map_decode       every 64 KiB page of the 16 MiB space at 12 offsets, as word
//                     reads, plus byte reads, then writes, against the reference
//    map_boundaries   both sides of every region edge, including $3A001F/$3A0020,
//                     $3C000F/$3C0010, $39FFFF/$3A0000 and $00007F/$000080
//    map_mirror       work RAM over $100000-$1FFFFF, palette over $400000-$7FFFFF and
//                     system ROM over $C00000-$CFFFFF fold onto one copy
//    map_waits        ROMWAIT 0 and 1, PWAIT 0 to 3, memory card 2, everything else 0
//    map_vector_swap  REG_SWPROM and REG_SWPBIOS move $000000-$00007F between the
//                     system ROM and the P ROM; other latch writes, mirrors outside
//                     the latch range and reads leave it alone
//    map_tas          TAS's read-modify-write in every region and at both lanes, with the
//                     slowest waits: the write has its own, one strobe pulse in each half,
//                     nothing driven or strobed between them
//    map_iack         FC = 111 gets /VPA, no /DTACK, no select and no strobe
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_cpu_map_tb;

    `include "ng_map_ref.svh"

    //-----------------------------------------------------------------------------------
    // DUT signals
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        as_n = 1'b1, rd_wr_n = 1'b1, uds_n = 1'b1, lds_n = 1'b1;
    logic [23:1] adr = '0;
    logic [ 2:0] fc = 3'b101;
    logic        dtack_n, vpa_n, dat_oe;
    logic [15:0] dat;
    logic        romwait = 1'b0;
    logic [ 1:0] pwait = 2'd0;
    logic [ 3:0] region;
    logic        bios_vec;
    logic        prom_rd, srom_rd, pbank_wr, wram_wr;
    logic [23:1] prom_adr;
    logic [16:1] srom_adr;
    logic [15:1] wram_adr;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [21:1] dev_adr;
    logic [ 1:0] be;
    logic [15:0] prom_dat, srom_dat, wram_dat, io_dat, sys_dat, lspc_dat, pal_dat, mcard_dat;

    always #20.69 clk = ~clk;

    // Device models answer from the address the map gives them, so a wrong address
    // shows up as wrong data as well as in the address checks.
    assign prom_dat  = pattern({11'd0, prom_adr[21:1]});
    assign srom_dat  = srom_adr ^ 16'hA5A5;
    assign wram_dat  = {1'b0, wram_adr} ^ 16'h3C3C;
    assign io_dat    = stub_dat(R_IO, dev_adr);
    assign sys_dat   = stub_dat(R_SYS, dev_adr);
    assign lspc_dat  = stub_dat(R_LSPC, dev_adr);
    assign pal_dat   = stub_dat(R_PAL, dev_adr);
    assign mcard_dat = stub_dat(R_MCARD, dev_adr);

    ng_cpu_map dut (
        .i_clk       ( clk       ), .i_rst_n     ( rst_n     ),
        .i_as_n      ( as_n      ), .i_rd_wr_n   ( rd_wr_n   ),
        .i_uds_n     ( uds_n     ), .i_lds_n     ( lds_n     ),
        .i_adr       ( adr       ), .i_fc        ( fc        ),
        .o_dtack_n   ( dtack_n   ), .o_vpa_n     ( vpa_n     ),
        .o_dat       ( dat       ), .o_dat_oe    ( dat_oe    ),
        .i_romwait   ( romwait   ), .i_pwait     ( pwait     ),
        .o_region    ( region    ), .o_bios_vec  ( bios_vec  ),
        .o_prom_rd   ( prom_rd   ), .o_prom_adr  ( prom_adr  ), .i_prom_dat ( prom_dat ), .i_prom_ready ( 1'b1 ),
        .o_pbank_wr  ( pbank_wr  ),
        .o_srom_rd   ( srom_rd   ), .o_srom_adr  ( srom_adr  ), .i_srom_dat ( srom_dat ),
        .o_wram_adr  ( wram_adr  ), .o_wram_wr   ( wram_wr   ), .i_wram_dat ( wram_dat ),
        .o_dev_sel   ( dev_sel   ), .o_dev_rd    ( dev_rd    ), .o_dev_wr   ( dev_wr   ),
        .o_dev_adr   ( dev_adr   ), .o_be        ( be        ),
        .i_io_dat    ( io_dat    ), .i_sys_dat   ( sys_dat   ), .i_lspc_dat ( lspc_dat ),
        .i_pal_dat   ( pal_dat   ), .i_mcard_dat ( mcard_dat )
    );

    bit m_bios_vec;                             // The reference's vector latch

    // Expected read data from this bench's device models.
    function automatic logic [15:0] exp_rdat(input exp_t e);
        case (e.region)
            R_PROM, R_PWIN: exp_rdat = pattern(e.off >> 1);
            R_VEC, R_SROM:  exp_rdat = 16'((e.off >> 1) ^ 'hA5A5);
            R_WRAM:         exp_rdat = 16'((e.off >> 1) ^ 'h3C3C);
            default:        exp_rdat = stub_dat(e.region, e.dadr);
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int failures = 0;
    int n_cycles = 0;
    int n_dec_rd [NREG];
    int n_dec_wr [NREG];
    int n_mirror [NREG];
    bit wait_seen [NREG][4];

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_cpu_map_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    bit tas = 0;                                // TAS: /AS stays low from a read to the next write

    //-----------------------------------------------------------------------------------
    // One bus cycle. be is {even, odd}. Checks everything against ref_decode.
    //-----------------------------------------------------------------------------------
    task automatic bus(input int a, input bit rd, input logic [1:0] be_in,
                       input logic [2:0] fc_in, input string name);
        exp_t        e;
        int          k, dt, n_rdp, n_wrp, n_wram, n_pbank, n_prom, n_srom;
        bit          sel_ok, adr_ok, oe_ok;
        logic [15:0] got;
        string       where;
        e = ref_decode(a, m_bios_vec, romwait, pwait);
        where = $sformatf("%s $%06h %s be=%b", RNAME[e.region], a & 'hFFFFFE, rd ? "rd" : "wr", be_in);
        if (tas && !rd) repeat (4) begin         // S8-S11: /AS low, no strobe, no drive
            @(negedge clk);
            check(!as_n && dtack_n && !dat_oe && !dev_rd && !dev_wr && !wram_wr && !prom_rd && !srom_rd && !pbank_wr, name, {where, ": not idle between TAS's halves"});
        end
        @(negedge clk);                          // S0
        fc = fc_in; adr = 23'(a >> 1); rd_wr_n = 1'b1;
        @(negedge clk);                          // S1
        @(negedge clk);                          // S2
        as_n = 1'b0;
        if (rd) {uds_n, lds_n} = ~be_in; else rd_wr_n = 1'b0;
        k = 0; dt = -1; n_rdp = 0; n_wrp = 0; n_wram = 0; n_pbank = 0; n_prom = 0; n_srom = 0;
        sel_ok = 1; adr_ok = 1; oe_ok = 1; got = 'x;
        forever begin
            @(posedge clk);                      // End of state k after /AS
            if (!dtack_n && dt < 0) dt = k;
            n_rdp   += dev_rd;  n_wrp  += dev_wr;
            n_wram  += wram_wr; n_pbank += pbank_wr;
            n_prom  += prom_rd; n_srom += srom_rd;
            if (fc_in != 3'b111) begin
                if (region != 4'(e.region)) sel_ok = 0;
                if (dev_sel != e.sel) sel_ok = 0;
                if (e.sel != 0 && dev_adr != e.dadr) adr_ok = 0;
                if (dat_oe != rd) oe_ok = 0;
            end else begin
                if (region != 4'(R_IACK) || dev_sel != 0 || vpa_n || dat_oe) sel_ok = 0;
            end
            if (dt >= 0 && k == dt + 2) got = dat;   // End of S6
            if (dt >= 0 && k == dt + 2) break;
            if (k > 24) break;                   // No /DTACK
            @(negedge clk);
            k++;
            if (!rd && k == 2) {uds_n, lds_n} = ~be_in;   // S4
        end
        @(negedge clk);                          // S7
        as_n = !(tas && rd); uds_n = 1'b1; lds_n = 1'b1; rd_wr_n = 1'b1;
        n_cycles++;

        if (fc_in == 3'b111) begin
            check(dt < 0, "map_iack", {where, ": /DTACK on interrupt acknowledge"});
            check(sel_ok, "map_iack", {where, ": IACK must assert /VPA only"});
            check(n_rdp + n_wrp + n_wram + n_pbank == 0, "map_iack", {where, ": strobe on IACK"});
            return;
        end
        check(vpa_n, name, {where, ": /VPA on a memory cycle"});
        check(sel_ok, name, $sformatf("%s: region/select wrong (region %0d sel %b)", where,
                                      region, dev_sel));
        check(adr_ok, name, $sformatf("%s: device offset %h, want %h", where, dev_adr, e.dadr));
        check(oe_ok, name, {where, ": data-bus drive wrong"});
        check(dt == 2 + 2 * e.waits, "map_waits",
              $sformatf("%s: /DTACK %0d states after /AS, want %0d", where, dt, 2 + 2 * e.waits));
        if (dt == 2 + 2 * e.waits) wait_seen[e.region][e.waits] = 1;
        if (rd) begin
            check(got === exp_rdat(e), name, $sformatf("%s: read %h, want %h", where, got, exp_rdat(e)));
            check(n_rdp == (e.sel != 0) && n_wrp == 0 && n_wram == 0 && n_pbank == 0, name,
                  $sformatf("%s: strobes rd %0d wr %0d wram %0d pbank %0d", where, n_rdp, n_wrp,
                            n_wram, n_pbank));
            check((n_prom > 0) == (e.region == R_PROM || e.region == R_PWIN), name,
                  {where, ": P ROM read select"});
            check((n_srom > 0) == (e.region == R_SROM || e.region == R_VEC), name,
                  {where, ": system ROM read select"});
            if (e.region == R_PROM || e.region == R_PWIN)
                check(prom_adr[23:22] == 0, name, {where, ": P ROM address above 4 MiB"});
            n_dec_rd[e.region]++;
        end else begin
            check(n_wrp == (e.sel != 0) && n_rdp == 0 && n_wram == (e.region == R_WRAM) &&
                  n_pbank == (e.region == R_PWIN) && n_prom == 0 && n_srom == 0, name,
                  $sformatf("%s: strobes rd %0d wr %0d wram %0d pbank %0d", where, n_rdp, n_wrp,
                            n_wram, n_pbank));
            n_dec_wr[e.region]++;
            // The reference's vector latch follows REG_SWPBIOS and REG_SWPROM.
            if (e.region == R_SYS && e.dadr == 1) m_bios_vec = 1;
            if (e.region == R_SYS && e.dadr == 9) m_bios_vec = 0;
        end
        if (e.mirror) n_mirror[e.region]++;
        check(bios_vec == m_bios_vec, "map_vector_swap",
              $sformatf("%s: vector latch %0d, want %0d", where, bios_vec, m_bios_vec));
    endtask

    task automatic rd16(input int a, input string name); bus(a, 1, 2'b11, 3'b101, name); endtask
    task automatic wr16(input int a, input string name); bus(a, 0, 2'b11, 3'b101, name); endtask
    task automatic rd8 (input int a, input string name);
        bus(a, 1, (a & 1) ? 2'b01 : 2'b10, 3'b101, name);
    endtask
    task automatic wr8 (input int a, input string name);
        bus(a, 0, (a & 1) ? 2'b01 : 2'b10, 3'b101, name);
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    int offs [12] = '{'h0000, 'h0002, 'h000E, 'h0010, 'h001E, 'h0020, 'h007E, 'h0080,
                      'h1FFE, 'h2000, 'h8000, 'hFFFE};
    int edges [35] = '{'h000000, 'h00007E, 'h000080, 'h0FFFFE, 'h100000, 'h10F300, 'h10FFFE,
                     'h110000, 'h1FFFFE, 'h200000, 'h2FFFFE, 'h300000, 'h39FFFE, 'h3A0000,
                     'h3A001E, 'h3A0020, 'h3AFFFE, 'h3BFFFE, 'h3C0000, 'h3C000E, 'h3C0010,
                     'h3DFFFE, 'h3FFFFE, 'h400000, 'h401FFE, 'h402000, 'h7FFFFE, 'h800000,
                     'hBFFFFE, 'hC00000, 'hC1FFFE, 'hC20000, 'hCFFFFE, 'hD00000, 'hFFFFFE};

    initial begin
        m_bios_vec = 1;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);
        check(bios_vec == 1'b1, "map_reset", "vector latch off after reset");
        check(dtack_n && vpa_n && !dat_oe && region == 0, "map_reset", "bus outputs busy at idle");
        $display("[ng_cpu_map_tb] check map_reset done");

        // Every page at 12 offsets, word reads (BIOS vectors on, then off for page 0).
        for (int p = 0; p < 256; p++)
            foreach (offs[i]) rd16((p << 16) | offs[i], "map_decode");
        for (int p = 0; p < 256; p++) begin
            rd8((p << 16) | 'h0101, "map_decode");
            rd8((p << 16) | 'h8000, "map_decode");
            wr16((p << 16) | 'h0040, "map_decode");
            wr8((p << 16) | 'h4041, "map_decode");
        end
        $display("[ng_cpu_map_tb] check map_decode done: %0d cycles", n_cycles);

        foreach (edges[i]) begin
            rd16(edges[i], "map_boundaries");
            rd8(edges[i] + 1, "map_boundaries");
            wr16(edges[i], "map_boundaries");
        end
        $display("[ng_cpu_map_tb] check map_boundaries done");

        // Mirrors: the same offset through every copy.
        for (int c = 0; c < 16; c++) begin
            rd16('h100000 + c * 'h10000 + 'h1234, "map_mirror");
            wr16('h100000 + c * 'h10000 + 'hFFFE, "map_mirror");
            rd16('hC00000 + (c & 7) * 'h20000 + 'h1ABC, "map_mirror");
        end
        for (int c = 0; c < 512; c += 37) begin
            rd16('h400000 + c * 'h2000 + 'h0ACE, "map_mirror");
            wr16('h400000 + c * 'h2000 + 'h1FFE, "map_mirror");
        end
        $display("[ng_cpu_map_tb] check map_mirror done");

        // Wait states: every ROMWAIT and PWAIT setting.
        for (int w = 0; w < 2; w++) begin
            romwait = w[0];
            rd16('h000100, "map_waits"); rd16('h0FFFFE, "map_waits"); wr16('h000200, "map_waits");
            rd16('h000000, "map_waits");         // BIOS vectors: system ROM timing
        end
        romwait = 1'b0;
        for (int w = 0; w < 4; w++) begin
            pwait = w[1:0];
            rd16('h200000, "map_waits"); rd8('h2ABCDF, "map_waits"); wr16('h200000, "map_waits");
            rd16('h000100, "map_waits");         // PWAIT leaves the fixed bank alone
        end
        pwait = 2'd0;
        rd16('h800000, "map_waits"); wr8('hBFFFFF, "map_waits");
        $display("[ng_cpu_map_tb] check map_waits done");

        // Vector latch.
        wr8('h3A0013, "map_vector_swap");        // REG_SWPROM: cartridge vectors
        check(!bios_vec, "map_vector_swap", "REG_SWPROM did not clear the latch");
        rd16('h000000, "map_vector_swap"); rd16('h00007E, "map_vector_swap");
        rd16('h3A0002, "map_vector_swap");       // A read never moves it
        wr8('h3A0023, "map_vector_swap");        // Outside the latch range (A4-A1 = 1)
        wr8('h3A0001, "map_vector_swap");        // REG_NOSHADOW, another latch
        wr8('h3A000F, "map_vector_swap");        // REG_PALBANK1
        check(!bios_vec, "map_vector_swap", "latch moved by another write");
        romwait = 1'b1;
        rd16('h000000, "map_vector_swap");       // Cartridge vectors take ROMWAIT
        romwait = 1'b0;
        wr16('h3A0002, "map_vector_swap");       // REG_SWPBIOS as a word write
        check(bios_vec, "map_vector_swap", "REG_SWPBIOS did not set the latch");
        rd16('h000000, "map_vector_swap"); rd16('h000080, "map_vector_swap");
        wr8('h3A0013, "map_vector_swap"); wr8('h3A0003, "map_vector_swap");
        check(bios_vec, "map_vector_swap", "REG_SWPBIOS byte write did not set the latch");
        $display("[ng_cpu_map_tb] check map_vector_swap done");

        romwait = 1; pwait = 3; tas = 1;
        foreach (edges[i]) for (int lane = 0; lane < 2; lane++) begin
            rd8(edges[i] + lane, "map_tas");
            wr8(edges[i] + lane, "map_tas");
        end
        romwait = 0; pwait = 0; tas = 0;
        $display("[ng_cpu_map_tb] check map_tas done");

        // Interrupt acknowledge, at the address the 68000 puts out for level 1-7.
        for (int l = 1; l < 8; l++) bus('hFFFFF0 | (l << 1), 1, 2'b01, 3'b111, "map_iack");
        $display("[ng_cpu_map_tb] check map_iack done");

        // Coverage: every region decoded for read and write, mirrors, wait settings.
        for (int r = R_PROM; r <= R_NONE; r++) begin
            check(n_dec_rd[r] > 0 && n_dec_wr[r] > 0 || (r == R_VEC && n_dec_rd[r] > 0),
                  "map_decode", $sformatf("region %s not covered (rd %0d wr %0d)", RNAME[r],
                                          n_dec_rd[r], n_dec_wr[r]));
            $display("[ng_cpu_map_tb]   %-5s reads %5d writes %5d mirror copies %4d waits %b%b%b%b",
                     RNAME[r], n_dec_rd[r], n_dec_wr[r], n_mirror[r], wait_seen[r][3],
                     wait_seen[r][2], wait_seen[r][1], wait_seen[r][0]);
        end
        check(n_mirror[R_WRAM] > 0 && n_mirror[R_PAL] > 0 && n_mirror[R_SROM] > 0, "map_mirror",
              "a mirror was not exercised");
        check(wait_seen[R_PROM][0] && wait_seen[R_PROM][1], "map_waits", "ROMWAIT 0/1 not seen");
        check(wait_seen[R_PWIN][0] && wait_seen[R_PWIN][1] && wait_seen[R_PWIN][2] &&
              wait_seen[R_PWIN][3], "map_waits", "PWAIT 0-3 not seen");
        check(wait_seen[R_MCARD][2], "map_waits", "memory card 2 waits not seen");

        if (failures != 0) $fatal(1, "[ng_cpu_map_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_cpu_map_tb] PASS: map_reset, map_decode, map_boundaries, map_mirror, map_waits, map_vector_swap, map_tas, map_iack (%0d bus cycles)",
                 n_cycles);
        $finish;
    end

    initial begin
        #50ms;
        $fatal(1, "[ng_cpu_map_tb] FAIL: timeout");
    end

endmodule : ng_cpu_map_tb
`default_nettype wire
