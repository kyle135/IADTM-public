// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_zmc. The bench drives Z80 bus cycles as zil_z80 does,
//  each strobe held for several master clocks, and compares the outputs every clock
//  with a reference model written from the tables in ng_zmc's header. The M ROM, RAM
//  and YM2610 read data are functions of the address the bench can recompute; the M
//  ROM answers each request after a random 1-8 clocks, with junk on its data bus in
//  every other clock, and the bench, like the Z80, holds its strobes while /WAIT is low.
//  Named checks:
//    zmc_reset      linear banks, NMI off and none pending, both latches 0
//    zmc_map        every Z80 address under 64 random bank sets: M ROM address, the
//                   M ROM or RAM select and the read data
//    zmc_bank       every port low byte read with random high bytes: only $x8-$xB move
//                   a bank, by A1-A0, truncated to 8, 7, 6 and 5 bits; writes to those
//                   ports and memory reads do not
//    zmc_io_read    port $00 reads the command, $04-$07 the YM2610, others $FF
//    zmc_strobes    one YM2610 or RAM write pulse per cycle however long the strobe;
//                   none from reads, the ROM area or other ports
//    zmc_nmi        pending set by a command and cleared by a port $00 read; enabled by
//                   a write of $08 and disabled by $18 only; /NMI = enabled and pending
//    zmc_latches    the command set by the 68000 and cleared by a port $00 write; the
//                   reply set by a port $0C write
//    zmc_race       a command in the first clock of a port $00 read stays pending
//    zmc_iack       an interrupt acknowledge reads $FF and changes nothing
//    zmc_mrom_port  one M ROM request per M ROM read, in its first clock, and none from
//                   RAM reads, writes, I/O or acknowledges; /WAIT low exactly from each
//                   request to its acknowledge; every latency 1-8 seen
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_zmc_tb;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic [15:0] adr = 16'h0000;
    logic [ 7:0] wdat = 8'h00;
    logic        m1_n = 1'b1, mreq_n = 1'b1, iorq_n = 1'b1, rd_n = 1'b1, wr_n = 1'b1;
    logic [ 7:0] rdat;
    logic        nmi_n;
    logic        mrom_req, zram_wr, ym_wr, wait_n;
    logic        mrom_ack = 1'b0;
    logic [18:0] mrom_adr;
    logic [10:0] zram_adr;
    logic [ 1:0] ym_a;
    logic        cmd_wr = 1'b0;
    logic [ 7:0] cmd_in = 8'h00;
    logic [ 7:0] reply, cmd;
    logic        nmi_en, nmi_pend;
    logic [31:0] banks;
    logic [ 7:0] mrom_dat, zram_dat, ym_dat;
    logic [ 7:0] mrom_q, mrom_junk = 8'h00;

    always #20.69 clk = ~clk;

    // Memory and YM2610 stand-ins: RAM data from the address one clock earlier (a
    // registered memory), M ROM data only in its acknowledge clock (MROM_PORT below),
    // the YM2610 combinational from its port.
    function automatic logic [7:0] rom_byte(input logic [18:0] a);
        return a[7:0] ^ a[15:8] ^ {5'd0, a[18:16]} ^ 8'h5C;
    endfunction
    function automatic logic [7:0] ram_byte(input logic [10:0] a);
        return a[7:0] ^ {5'd0, a[10:8]} ^ 8'hA3;
    endfunction
    always @(posedge clk) begin
        mrom_q   <= rom_byte(mrom_adr);
        zram_dat <= ram_byte(zram_adr);
    end
    assign mrom_dat = mrom_ack ? mrom_q : mrom_junk;
    assign ym_dat = {6'h2B, ym_a};

    ng_zmc dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_adr ( adr ), .i_dat ( wdat ), .i_m1_n ( m1_n ), .i_mreq_n ( mreq_n ),
        .i_iorq_n ( iorq_n ), .i_rd_n ( rd_n ), .i_wr_n ( wr_n ),
        .o_dat ( rdat ), .o_nmi_n ( nmi_n ),
        .o_mrom_req ( mrom_req ), .o_mrom_adr ( mrom_adr ), .i_mrom_ack ( mrom_ack ),
        .i_mrom_dat ( mrom_dat ), .o_wait_n ( wait_n ),
        .o_zram_adr ( zram_adr ), .o_zram_wr ( zram_wr ), .i_zram_dat ( zram_dat ),
        .o_ym_wr ( ym_wr ), .o_ym_a ( ym_a ), .i_ym_dat ( ym_dat ),
        .i_cmd_wr ( cmd_wr ), .i_cmd ( cmd_in ), .o_reply ( reply ),
        .o_cmd ( cmd ), .o_nmi_en ( nmi_en ), .o_nmi_pend ( nmi_pend ), .o_banks ( banks ));

    //-----------------------------------------------------------------------------------
    // Reference model
    //-----------------------------------------------------------------------------------
    localparam logic [15:0] IACK_ADR [4] = '{16'h0000, 16'h0008, 16'h000B, 16'h000C};
    int          failures = 0;
    int          m_bank [4];                    // Windows 0-3 ($F000, $E000, $C000, $8000)
    logic [ 7:0] m_cmd, m_reply;
    bit          m_en, m_pend;
    int          n_ym_wr = 0, n_ram_wr = 0, n_bank = 0, n_map = 0;
    string       phase = "zmc_reset";

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_zmc_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom (or $urandom_range); a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    //-----------------------------------------------------------------------------------
    // M ROM port: acknowledge each request a random 1-8 clocks later; /WAIT must be low
    // from the request to the acknowledge and high in every other clock.
    //-----------------------------------------------------------------------------------
    int          mrom_left = 0, n_mrom_req = 0;
    bit          mrom_lat_seen [1:8];

    always @(posedge clk) begin : MROM_PORT
        bit ack_next;
        int lat;
        ack_next = 1'b0;
        mrom_junk <= 8'(urand());
        if (!rst_n) begin
            mrom_left = 0;
        end else begin
            check(wait_n == !(mrom_req || mrom_left != 0 || mrom_ack), "zmc_mrom_port",
                  $sformatf("/WAIT %0d, request %0d, %0d clocks to the acknowledge", wait_n,
                            mrom_req, mrom_left));
            if (mrom_req) begin
                check(mrom_left == 0, "zmc_mrom_port", "a request before the last acknowledge");
                lat = $urandom_range(1, 8);
                mrom_lat_seen[lat] = 1;
                mrom_left = lat;
                n_mrom_req++;
            end
            if (mrom_left != 0) begin
                mrom_left--;
                ack_next = (mrom_left == 0);
            end
        end
        mrom_ack <= ack_next;
    end : MROM_PORT

    task automatic model_reset;
        m_bank = '{'h1E, 'h0E, 'h06, 'h02};
        m_cmd = 0; m_reply = 0; m_en = 0; m_pend = 0;
    endtask

    // The M ROM byte address of Z80 address z, with plain range comparisons.
    function automatic int ref_mrom(input int z);
        if (z < 'h8000)      return z;
        else if (z < 'hC000) return (m_bank[3] % 32) * 'h4000 + (z - 'h8000);
        else if (z < 'hE000) return (m_bank[2] % 64) * 'h2000 + (z - 'hC000);
        else if (z < 'hF000) return (m_bank[1] % 128) * 'h1000 + (z - 'hE000);
        else                 return m_bank[0] * 'h800 + (z - 'hF000);
    endfunction

    function automatic logic [7:0] ref_io(input logic [7:0] p);
        if (p == 8'h00)                   return m_cmd;
        else if (p >= 8'h04 && p <= 8'h07) return {6'h2B, p[1:0]};
        else                              return 8'hFF;
    endfunction

    // Every clock the bus is idle: the latches, banks and /NMI against the model, which
    // the bus tasks update just after each negedge.
    always @(negedge clk) begin : COMPARE
        #3;
        if (rst_n && mreq_n && iorq_n && !cmd_wr) begin
            check(cmd == m_cmd && reply == m_reply, phase,
                  $sformatf("command %h reply %h, want %h %h", cmd, reply, m_cmd, m_reply));
            check(nmi_en == m_en && nmi_pend == m_pend && nmi_n == !(m_en && m_pend), phase,
                  $sformatf("NMI en %0d pend %0d /NMI %0d, want %0d %0d", nmi_en, nmi_pend,
                            nmi_n, m_en, m_pend));
            check(banks == {3'd0, 5'(m_bank[3]), 2'd0, 6'(m_bank[2]), 1'b0, 7'(m_bank[1]),
                            8'(m_bank[0])}, phase,
                  $sformatf("banks %h, want %0h %0h %0h %0h", banks, m_bank[3], m_bank[2],
                            m_bank[1], m_bank[0]));
        end
    end : COMPARE

    //-----------------------------------------------------------------------------------
    // Bus cycles. T1 sets the address; the strobes are held `hold` clocks, and longer
    // while /WAIT is low; the bench samples the read data and the pulses meanwhile. The
    // model changes once the cycle ends (the DUT has acted on the first clock of the
    // strobe by then). Every cycle but an M ROM read must give no M ROM request.
    //-----------------------------------------------------------------------------------
    task automatic idle_bus;
        m1_n = 1; mreq_n = 1; iorq_n = 1; rd_n = 1; wr_n = 1;
    endtask

    task automatic cycle(input bit io, input bit is_wr, input logic [15:0] a, input logic [7:0] d,
                         input int hold, output logic [7:0] got, output int pulses_ym,
                         output int pulses_ram);
        int k, pulses_req;
        bit rom_rd;
        rom_rd = !io && !is_wr && a < 16'hF800;
        @(negedge clk);
        adr = a; wdat = d; idle_bus();
        @(negedge clk);
        if (io) iorq_n = 0; else mreq_n = 0;
        if (is_wr) wr_n = 0; else rd_n = 0;
        pulses_ym = 0; pulses_ram = 0; pulses_req = 0;
        k = 0;
        while (k < hold || !wait_n) begin
            @(posedge clk);
            pulses_ym += ym_wr; pulses_ram += zram_wr; pulses_req += mrom_req;
            if (k == 0) check(mrom_req == rom_rd, "zmc_mrom_port",
                              $sformatf("%s $%04h: request %0d in the first clock",
                                        io ? "I/O" : "memory", a, mrom_req));
            @(negedge clk);
            k++;
        end
        #1 got = rdat;
        check(pulses_req == int'(rom_rd), "zmc_mrom_port",
              $sformatf("%s %s $%04h: %0d M ROM requests", io ? "I/O" : "memory",
                        is_wr ? "write" : "read", a, pulses_req));
        idle_bus();
    endtask

    task automatic mem_rd(input logic [15:0] a, input string name);
        logic [7:0] got;
        int py, pr, want_adr;
        want_adr = ref_mrom(int'(a));
        @(negedge clk);
        adr = a; idle_bus();
        #1 if (a < 16'hF800) check(mrom_adr == 19'(want_adr), name,
              $sformatf("$%04h: M ROM $%05h, want $%05h", a, mrom_adr, want_adr));
        cycle(0, 0, a, 8'h00, 2, got, py, pr);
        if (a >= 16'hF800)
            check(got == ram_byte(a[10:0]), name, $sformatf("$%04h: RAM read %h", a, got));
        else
            check(got == rom_byte(19'(want_adr)), name, $sformatf("$%04h: M ROM read %h, want %h",
                  a, got, rom_byte(19'(want_adr))));
        check(py == 0 && pr == 0, name, "a read gave a write pulse");
        n_map++;
    endtask

    task automatic mem_wr(input logic [15:0] a, input logic [7:0] d, input int hold);
        logic [7:0] got;
        int py, pr;
        cycle(0, 1, a, d, hold, got, py, pr);
        check(pr == (a >= 16'hF800) && py == 0, "zmc_strobes",
              $sformatf("memory write $%04h: %0d RAM pulses", a, pr));
        n_ram_wr += pr;
    endtask

    task automatic io_rd(input logic [15:0] a, input int hold, input string name);
        logic [7:0] got, want;
        int py, pr;
        want = ref_io(a[7:0]);
        cycle(1, 0, a, 8'h00, hold, got, py, pr);
        check(got == want, name, $sformatf("IN ($%04h) read %h, want %h", a, got, want));
        check(py == 0 && pr == 0, name, "an I/O read gave a write pulse");
        // The model's side effects.
        if (a[7:0] == 8'h00) m_pend = 0;
        if (a[3:2] == 2'b10) begin m_bank[a[1:0]] = (int'(a[15:8]) % (256 >> a[1:0])); n_bank++; end
    endtask

    task automatic io_wr(input logic [15:0] a, input logic [7:0] d, input int hold);
        logic [7:0] got;
        int py, pr;
        cycle(1, 1, a, d, hold, got, py, pr);
        check(py == (a[7:2] == 6'b000001) && pr == 0, "zmc_strobes",
              $sformatf("OUT ($%04h): %0d YM2610 pulses", a, py));
        n_ym_wr += py;
        if (a[7:0] == 8'h00) m_cmd = 0;
        if (a[7:0] == 8'h08) m_en = 1;
        if (a[7:0] == 8'h18) m_en = 0;
        if (a[7:0] == 8'h0C) m_reply = d;
    endtask

    task automatic command(input logic [7:0] c);
        @(negedge clk);
        cmd_in = c; cmd_wr = 1;
        @(negedge clk);
        cmd_wr = 0;
        m_cmd = c; m_pend = 1;
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        logic [15:0] a;
        void'($urandom(32'h4E47_0004));
        model_reset();
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);
        $display("[ng_zmc_tb] check zmc_reset: linear banks, NMI off, latches 0");

        // zmc_map: every address once, under a new random bank set every 1024.
        phase = "zmc_map";
        for (int z = 0; z < 65536; z++) begin
            if (z % 1024 == 0)
                for (int w = 0; w < 4; w++)
                    io_rd({8'(urand()), 6'b0000_10, 2'(w)}, 2, "zmc_map");
            mem_rd(16'(z), "zmc_map");
        end
        $display("[ng_zmc_tb] check zmc_map: %0d reads", n_map);

        // zmc_bank: every port low byte, random high byte, then a check read per window.
        phase = "zmc_bank";
        for (int p = 0; p < 256; p++) begin
            io_rd({8'(urand()), 8'(p)}, 3, "zmc_bank");
            mem_rd(16'hF7FF, "zmc_bank"); mem_rd(16'hEFFF, "zmc_bank");
            mem_rd(16'hDFFF, "zmc_bank"); mem_rd(16'hBFFF, "zmc_bank");
        end
        for (int k = 0; k < 64; k++) begin   // writes to bank ports and memory reads at $xx08
            io_wr({8'(urand()), 4'(urand()), 2'b10, 2'(urand())}, 8'(urand()), 3);
            mem_rd({8'(urand()), 8'h08}, "zmc_bank");
        end
        $display("[ng_zmc_tb] check zmc_bank: %0d bank selects", n_bank);

        // zmc_io_read and zmc_strobes
        phase = "zmc_io_read";
        command(8'h96);
        for (int p = 0; p < 256; p++) begin
            if (p == 0) command(8'(p + 1));
            io_rd({8'(urand()), 8'(p)}, $urandom_range(2, 8), "zmc_io_read");
        end
        phase = "zmc_strobes";
        for (int k = 0; k < 400; k++) begin
            a = 16'(urand());
            if (k % 4 == 0) a[7:2] = 6'b000001;
            if (a[7:0] == 8'h08 || a[7:0] == 8'h18 || a[7:0] == 8'h00 || a[7:0] == 8'h0C)
                a[7:0] = 8'h55;
            io_wr(a, 8'(urand()), $urandom_range(2, 12));
            mem_wr(16'(urand()) | ((k % 2) ? 16'hF800 : 16'h0000), 8'(urand()),
                   $urandom_range(2, 12));
        end
        check(n_ym_wr >= 100 && n_ram_wr >= 150, "zmc_strobes", "too few write pulses");
        $display("[ng_zmc_tb] check zmc_strobes: %0d YM2610 and %0d RAM write pulses", n_ym_wr,
                 n_ram_wr);

        // zmc_nmi: enable and disable by port, pending by command and read.
        phase = "zmc_nmi";
        io_rd(16'h0000, 2, "zmc_nmi");
        command(8'h11);                          // pending, not enabled
        io_wr(16'h1208, 8'h00, 3);               // enable (high byte ignored)
        io_wr(16'h0028, 8'h00, 3);               // not a gate port
        io_wr(16'h0009, 8'h00, 3);
        io_rd(16'hAB00, 3, "zmc_nmi");           // clears pending
        command(8'h22);
        io_wr(16'h0018, 8'h00, 3);               // disable while pending
        io_wr(16'h0008, 8'h00, 3);               // enable again: /NMI at once
        io_wr(16'h0038, 8'h00, 3);               // not a gate port
        io_rd(16'h0100, 3, "zmc_nmi");
        $display("[ng_zmc_tb] check zmc_nmi done");

        // zmc_latches
        phase = "zmc_latches";
        command(8'h5A);
        io_wr(16'h4400, 8'h77, 3);               // clears the command
        io_wr(16'h000C, 8'hC9, 3);
        io_wr(16'hFF0C, 8'h3C, 3);
        io_wr(16'h001C, 8'h00, 3);               // not the reply port
        io_wr(16'h008C, 8'h00, 3);
        $display("[ng_zmc_tb] check zmc_latches done");

        // zmc_race: a command in the first clock of a port $00 read.
        phase = "zmc_race";
        @(negedge clk);
        adr = 16'h0000; idle_bus();
        @(negedge clk);
        iorq_n = 0; rd_n = 0; cmd_in = 8'hE7; cmd_wr = 1;
        @(negedge clk);
        cmd_wr = 0;
        m_cmd = 8'hE7; m_pend = 1;               // set wins over the read's clear
        repeat (3) @(negedge clk);
        idle_bus();
        repeat (2) @(negedge clk);
        $display("[ng_zmc_tb] check zmc_race done");

        // zmc_iack: /M1 with /IORQ at an address whose low byte is a port.
        phase = "zmc_iack";
        foreach (IACK_ADR[i]) begin
            @(negedge clk);
            adr = IACK_ADR[i]; idle_bus(); m1_n = 0;
            @(negedge clk);
            iorq_n = 0;
            repeat (4) begin
                @(posedge clk);
                check(!ym_wr && !zram_wr && !mrom_req && wait_n, "zmc_iack",
                      "a pulse, request or /WAIT during IACK");
                @(negedge clk);
            end
            #1 check(rdat == 8'hFF, "zmc_iack", $sformatf("IACK read %h", rdat));
            idle_bus();
        end
        repeat (2) @(negedge clk);
        $display("[ng_zmc_tb] check zmc_iack done");

        // zmc_reset again, mid-run.
        phase = "zmc_reset";
        @(negedge clk) rst_n = 1'b0;
        model_reset();
        @(negedge clk) rst_n = 1'b1;
        repeat (2) @(negedge clk);

        begin
            int n_seen;
            n_seen = 0;
            foreach (mrom_lat_seen[l]) n_seen += mrom_lat_seen[l];
            $display("[ng_zmc_tb] check zmc_mrom_port: %0d requests, %0d of 8 latencies seen",
                     n_mrom_req, n_seen);
            check(n_seen == 8 && n_mrom_req >= 60000, "zmc_mrom_port", "too few requests or latencies");
        end

        if (failures != 0) $fatal(1, "[ng_zmc_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_zmc_tb] PASS: zmc_reset, zmc_map, zmc_bank, zmc_io_read, zmc_strobes, zmc_nmi, zmc_latches, zmc_race, zmc_iack, zmc_mrom_port");
        $finish;
    end : RUN

endmodule : ng_zmc_tb
`default_nettype wire
