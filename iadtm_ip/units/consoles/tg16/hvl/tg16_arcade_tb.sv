// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// tg16_arcade alone (FEAT-050), against a model written here from the register table in
// tg16_arcade.sv's header (an independent reading, not the RTL's code). Each bus cycle sets
// the address and data, checks o_mem, o_mem_adr and o_rdat against the model, then ends
// the cycle with i_end and steps the model. Directed checks first, then 40,000 random
// cycles weighted toward the data ports, offset writes and the add trigger.
module tg16_arcade_tb;
    logic        clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic        io, bank, wr, cyc_end;
    logic [7:0]  adr, wdat;
    logic [1:0]  bank_port;
    wire  [7:0]  rdat;
    wire         mem;
    wire  [20:0] mem_adr;

    tg16_arcade dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_io(io), .i_bank(bank), .i_adr(adr),
        .i_bank_port(bank_port), .i_wr(wr), .i_wdat(wdat), .i_end(cyc_end),
        .o_rdat(rdat), .o_mem(mem), .o_mem_adr(mem_adr));

    // ---------------------------------------------------------------- model
    int unsigned m_base [4], m_ofs [4], m_inc [4], m_ctl [4];
    int unsigned m_work, m_shift, m_rot;

    function automatic int unsigned sx16(int unsigned v, bit sgn);
        v &= 32'hFFFF;
        return (sgn && v[15]) ? (v | 32'hFFFF_0000) : v;
    endfunction

    function automatic int unsigned m_addr(int p);
        int unsigned a = m_base[p];
        if (m_ctl[p][1]) a += sx16(m_ofs[p], m_ctl[p][3]);
        return a & 32'h1F_FFFF;
    endfunction

    function automatic int unsigned m_add_ofs(int p, int unsigned ofs);
        return (m_base[p] + sx16(ofs, m_ctl[p][3])) & 32'hFF_FFFF;
    endfunction

    function automatic int signed cnt4(int unsigned v);
        v &= 4'hF;
        return v[3] ? int'(v) - 16 : int'(v);
    endfunction

    function automatic logic [7:0] m_read(bit is_io, logic [7:0] a);
        int p = a[5:4];
        if (!is_io) return 8'hFF;
        if (a[7:6] == 2'b00)
            case (a[3:0])
                2: return m_base[p][7:0];   3: return m_base[p][15:8]; 4: return m_base[p][23:16];
                5: return m_ofs[p][7:0];    6: return m_ofs[p][15:8];
                7: return m_inc[p][7:0];    8: return m_inc[p][15:8];
                9: return m_ctl[p][7:0];
                default: return 8'hFF;
            endcase
        case (a)
            8'hE0: return m_work[7:0];  8'hE1: return m_work[15:8];
            8'hE2: return m_work[23:16]; 8'hE3: return m_work[31:24];
            8'hE4: return m_shift[7:0]; 8'hE5: return m_rot[7:0];
            8'hFE: return 8'h10;        8'hFF: return 8'h51;
            default: return 8'hFF;
        endcase
    endfunction

    function automatic void m_step(int p);
        if (!m_ctl[p][0]) return;
        if (m_ctl[p][4]) m_base[p] = (m_base[p] + sx16(m_inc[p], m_ctl[p][2])) & 32'hFF_FFFF;
        else             m_ofs[p]  = (m_ofs[p] + m_inc[p]) & 32'hFFFF;
    endfunction

    function automatic void m_write(logic [7:0] a, logic [7:0] d);
        int p = a[5:4];
        if (a[7:6] == 2'b00) begin
            case (a[3:0])
                2: m_base[p][7:0]   = d;
                3: m_base[p][15:8]  = d;
                4: m_base[p][23:16] = d;
                5: begin m_ofs[p][7:0]  = d; if (m_ctl[p][6:5] == 2'b01) m_base[p] = m_add_ofs(p, m_ofs[p]); end
                6: begin m_ofs[p][15:8] = d; if (m_ctl[p][6:5] == 2'b10) m_base[p] = m_add_ofs(p, m_ofs[p]); end
                7: m_inc[p][7:0]  = d;
                8: m_inc[p][15:8] = d;
                9: m_ctl[p] = d;
                10: m_base[p] = m_add_ofs(p, m_ofs[p]);
                default: ;
            endcase
            return;
        end
        case (a)
            8'hE0: m_work[7:0]   = d;  8'hE1: m_work[15:8]  = d;
            8'hE2: m_work[23:16] = d;  8'hE3: m_work[31:24] = d;
            8'hE4: begin
                int signed n = cnt4(d);
                m_shift = d;
                m_work = (n >= 0) ? (m_work << n) : (m_work >> -n);
            end
            8'hE5: begin
                int signed n = cnt4(d);
                int k = (n >= 0) ? n : 32 + n;          // a right rotate by -n is a left one by 32 - n
                m_rot = d;
                if (k != 0) m_work = (m_work << k) | (m_work >> (32 - k));
            end
            default: ;
        endcase
    endfunction

    // ---------------------------------------------------------------- bus cycles
    int checks = 0, errors = 0;

    task automatic fail(string what);
        errors++;
        if (errors <= 20) $display("FAIL %s", what);
    endtask

    // One CPU cycle: kind 0 = I/O at $1Aaa, 1 = bank $40 + bp. Returns the model's data for
    // a data access (the RAM address) through ma.
    task automatic cycle(bit is_bank, logic [7:0] a, logic [1:0] bp, bit w, logic [7:0] d,
                         output int unsigned ma);
        bit data;
        int p;
        io = !is_bank; bank = is_bank; adr = a; bank_port = bp; wr = w; wdat = d; cyc_end = 1'b0;
        data = is_bank || (a[7:6] == 2'b00 && a[3:1] == 3'b000);
        p = is_bank ? bp : a[5:4];
        @(negedge clk);
        checks++;
        if (mem !== data) fail($sformatf("o_mem %b, expected %b (bank %b adr %02h)", mem, data, is_bank, a));
        ma = data ? m_addr(p) : 0;
        if (data) begin
            checks++;
            if (mem_adr !== 21'(ma))
                fail($sformatf("port %0d address %06h, expected %06h", p, mem_adr, ma));
        end
        else if (!w) begin
            checks++;
            if (rdat !== m_read(!is_bank, a))
                fail($sformatf("read $1A%02h = %02h, expected %02h", a, rdat, m_read(!is_bank, a)));
        end
        cyc_end = 1'b1;
        @(negedge clk);
        cyc_end = 1'b0; io = 1'b0; bank = 1'b0;
        if (data) m_step(p);
        else if (w) m_write(a, d);
    endtask

    task automatic wr_io(logic [7:0] a, logic [7:0] d);
        int unsigned ma; cycle(0, a, 0, 1, d, ma);
    endtask
    task automatic rd_io(logic [7:0] a, logic [7:0] expect_v, string what);
        int unsigned ma; cycle(0, a, 0, 0, 0, ma);
        checks++;
        if (rdat !== expect_v) fail($sformatf("%s: $1A%02h = %02h, expected %02h", what, a, rdat, expect_v));
    endtask
    task automatic data_at(bit is_bank, int p, int unsigned expect_a, string what);
        int unsigned ma;
        cycle(is_bank, is_bank ? 8'h00 : 8'(p << 4), 2'(p), 0, 0, ma);
        checks++;
        if (ma != expect_a) fail($sformatf("%s: address %06h, expected %06h", what, ma, expect_a));
    endtask

    initial begin
        int unsigned ma;
        io = 0; bank = 0; adr = 0; bank_port = 0; wr = 0; wdat = 0; cyc_end = 0;
        foreach (m_base[p]) begin m_base[p] = 0; m_ofs[p] = 0; m_inc[p] = 0; m_ctl[p] = 0; end
        m_work = 0; m_shift = 0; m_rot = 0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;

        // --- directed
        rd_io(8'hFF, 8'h51, "ID");
        rd_io(8'hFE, 8'h10, "version");
        rd_io(8'h40, 8'hFF, "unused $1A40");
        // Port 1: base $123456, auto-increment of the base by 1
        wr_io(8'h12, 8'h56); wr_io(8'h13, 8'h34); wr_io(8'h14, 8'h12);
        wr_io(8'h17, 8'h01); wr_io(8'h18, 8'h00); wr_io(8'h19, 8'h11);
        data_at(0, 1, 24'h123456 & 21'h1F_FFFF, "port 1 first");
        data_at(0, 1, 24'h123457 & 21'h1F_FFFF, "port 1 after one step");
        data_at(1, 1, 24'h123458 & 21'h1F_FFFF, "bank $41 is port 1");
        rd_io(8'h12, 8'h59, "port 1 base low after three steps");
        // Port 2: base + signed offset, stepping the offset by -2
        wr_io(8'h22, 8'h00); wr_io(8'h23, 8'h00); wr_io(8'h24, 8'h10);
        wr_io(8'h25, 8'hF0); wr_io(8'h26, 8'hFF);              // offset -16
        wr_io(8'h27, 8'hFE); wr_io(8'h28, 8'hFF);              // increment -2
        wr_io(8'h29, 8'h0B);                                    // A, N, o
        data_at(0, 2, 21'h0FFFF0, "port 2 base + signed offset");
        data_at(1, 2, 21'h0FFFEE, "port 2 offset stepped by -2");
        // Add trigger on $1AxA (offset now -20), and on the offset's high byte (6:5 = 10)
        wr_io(8'h2A, 8'h00);
        rd_io(8'h24, 8'h0F, "port 2 base high after $1A2A");
        rd_io(8'h22, 8'hEC, "port 2 base low after $1A2A");
        wr_io(8'h39, 8'h40); wr_io(8'h35, 8'h10); wr_io(8'h36, 8'h00);
        rd_io(8'h32, 8'h10, "port 3 base after an offset-high write");
        // Shift and rotate
        wr_io(8'hE0, 8'h01); wr_io(8'hE1, 8'h00); wr_io(8'hE2, 8'h00); wr_io(8'hE3, 8'h80);
        wr_io(8'hE4, 8'h04);                                    // << 4
        rd_io(8'hE0, 8'h10, "shift left 4, byte 0"); rd_io(8'hE3, 8'h00, "shift left 4, byte 3");
        wr_io(8'hE4, 8'h0C);                                    // >> 4
        rd_io(8'hE0, 8'h01, "shift right 4");
        wr_io(8'hE3, 8'h80); wr_io(8'hE5, 8'h01);               // rotate left 1: bit 31 to 0
        rd_io(8'hE0, 8'h03, "rotate left 1, byte 0"); rd_io(8'hE3, 8'h00, "rotate left 1, byte 3");
        wr_io(8'hE5, 8'h0F);                                    // rotate right 1
        rd_io(8'hE3, 8'h80, "rotate right 1, byte 3");
        $display("check arcade_directed: %0d checks", checks);

        // --- random
        for (int i = 0; i < 40000; i++) begin
            int r = $urandom_range(0, 99);
            int p = $urandom_range(0, 3);
            logic [7:0] d = 8'($urandom());
            if (r < 30)      cycle($urandom_range(0, 1), 8'(p << 4) | 8'($urandom_range(0, 1)), 2'(p), $urandom_range(0, 1), d, ma);
            else if (r < 60) wr_io(8'(p << 4) | 8'($urandom_range(2, 10)), d);
            else if (r < 75) cycle(0, 8'(p << 4) | 8'($urandom_range(0, 15)), 0, 0, 0, ma);
            else if (r < 90) wr_io(8'hE0 | 8'($urandom_range(0, 5)), d);
            else             cycle(0, 8'($urandom()), 0, 0, 0, ma);
        end
        $display("check arcade_random: %0d checks in all", checks);

        $display("tg16_arcade_tb: %0d checks, %0d errors", checks, errors);
        if (errors != 0) $fatal(1, "tg16_arcade_tb failed");
        $display("[PASS] tg16_arcade_tb");
        $finish;
    end
endmodule
`default_nettype wire
