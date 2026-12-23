//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        axim_sram_tb.sv
// Module:      axim_sram_tb
// Description: Self-checking testbench for sram_controller and the axim_sram AXI4-Lite
//              slave.
//
// Part 1 - sram_controller (`core_env`), directed, clock by clock:
//   C1: Reset: SRAM controls low, done_o low.
//   C2: Read without wait states: one access clock; done_o the clock after, with data_o.
//   C3: Write without wait states, byte enables 01, 10, 11 and 00; write data on data_io.
//   C4: Read with wait states: controls held while wait_i is high; data_o is the word
//       on the bus in the access's last clock.
//   C5: Write with wait states.
//   C6: go_i in the clock done_o is high starts the next access at once.
//   C7: go_i during an access is ignored.
//   C8: A read enables both byte lanes whatever be_i is; clock mirror.
//
// Part 2 - axim_sram (`axi_env`, 1024-word SRAM), five instances in parallel: D = 32, 16
//   and 64 with the default timing; D = 32 with IADTM_1000's (READ_WAIT 1, WRITE_SETUP,
//   WRITE_PULSE and WRITE_HOLD 1); D = 16 with 2, 2, 3 and 2.
//   An AXI4-Lite master drives the slave; an SRAM model with byte enables answers on
//   the pins and raises wait_i at random. Monitors check every clock: B and R held,
//   with their payload, until accepted; no B or R without an accepted request; at the
//   pins, never output and write enable together, nothing enabled without chip
//   enable, address, controls and write data unchanged during an access, the data bus
//   driven during a write; with write setup or hold, the write enable's setup, pulse and
//   hold lengths and the byte enables only inside the pulse. The SRAM model answers a
//   read with the inverted word until it has been presented for READ_WAIT whole clocks.
//   A byte-wide reference memory gives the expected read data.
//   A1: Reset: AWREADY, WREADY, ARREADY high; BVALID, RVALID low; SRAM idle.
//   A2: Every write strobe pattern over a known word; read back; one SRAM access per
//       half with a strobe set, none for a half without.
//   A3: AW before W and W before AW, by 1 to 3 clocks; B and R accepted late.
//   A4: Window edge: last word OKAY; the first address beyond the window and the
//       highest address return SLVERR (RDATA = 0) with no SRAM access.
//   A5: Low address bits within a beat are ignored.
//   A6: A writer and a reader at once: the read is not held behind the writes, and
//       both regions read back correctly.
//   A7: Random traffic with wait states, random strobes, channel order and response
//       delays, and addresses outside the window; the SRAM access count matches.
//   A9: A second write (its W arriving while the first is still running) and a second
//       read presented while the first response is held back: each waits, then both
//       complete in order with the right data.
//   A8: Reset during a stalled access: responses and the SRAM bus return to idle and
//       traffic resumes.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

//---------------------------------------------------------------------------------------
// sram_controller environment
//---------------------------------------------------------------------------------------
module core_env
(   output reg     done,
    output integer pass_count,
    output integer fail_count
);
    localparam integer AW = 26;
    localparam integer DW = 16;

    reg              clk     = 1'b0;
    reg              rst_n   = 1'b0;
    reg  [AW-1:0]    addr    = '0;
    reg              we      = 1'b0;
    reg  [DW-1:0]    wdata   = '0;
    reg  [1:0]       be      = 2'b11;
    reg              go      = 1'b0;
    reg              wait_in = 1'b0;

    wire             clk_o;
    wire [AW-1:0]    addr_o;
    wire             addr_valid_o;
    wire             cntl_reg_enable_o;
    wire             chip_enable_o;
    wire             output_enable_o;
    wire             write_en_o;
    wire             lower_byte_en_o;
    wire             upper_byte_en_o;
    wire [DW-1:0]    data_io;
    wire [DW-1:0]    data_o;
    wire             done_o;

    // SRAM model: drives the bus while the controller reads
    reg  [DW-1:0]    sram_rdata = 16'hCAFE;
    assign data_io = (chip_enable_o && output_enable_o && !write_en_o) ? sram_rdata : {DW{1'bz}};
    // Released-bus check at module scope: Verilator evaluates `=== 'z` on a tri-state net
    // correctly here, but not inside a task, where it always reads false.
    wire             data_io_released = (data_io === {DW{1'bz}});

    always #5 clk = ~clk;

    sram_controller #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW)) u_dut
    (   .clk_i             ( clk               ),
        .rst_n_i           ( rst_n             ),
        .addr_i            ( addr              ),
        .we_i              ( we                ),
        .data_i            ( wdata             ),
        .be_i              ( be                ),
        .go_i              ( go                ),
        .data_o            ( data_o            ),
        .done_o            ( done_o            ),
        .clk_o             ( clk_o             ),
        .addr_o            ( addr_o            ),
        .addr_valid_o      ( addr_valid_o      ),
        .cntl_reg_enable_o ( cntl_reg_enable_o ),
        .chip_enable_o     ( chip_enable_o     ),
        .output_enable_o   ( output_enable_o   ),
        .write_en_o        ( write_en_o        ),
        .lower_byte_en_o   ( lower_byte_en_o   ),
        .upper_byte_en_o   ( upper_byte_en_o   ),
        .data_io           ( data_io           ),
        .wait_i            ( wait_in           ));

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] core: %s @%t", lbl, $realtime);
        end
    endtask

    // Inputs change, and outputs are checked, 1 ns after a rising edge
    task automatic step();
        @(posedge clk);
        #1;
    endtask

    task automatic idle_ok(input string lbl);
        check($sformatf("%s: idle (no enables)", lbl),
              {chip_enable_o, addr_valid_o, output_enable_o, write_en_o, lower_byte_en_o, upper_byte_en_o} === 6'b0);
        check($sformatf("%s: bus released", lbl), data_io === sram_rdata || data_io_released);
    endtask

    task automatic access_ok(input string lbl, input bit w, input [AW-1:0] a, input [1:0] lanes);
        check($sformatf("%s: chip enable, address valid", lbl), chip_enable_o === 1'b1 && addr_valid_o === 1'b1);
        check($sformatf("%s: address", lbl), addr_o === a);
        check($sformatf("%s: output enable = read, write enable = write", lbl),
              output_enable_o === !w && write_en_o === w);
        check($sformatf("%s: byte enables", lbl), {upper_byte_en_o, lower_byte_en_o} === lanes);
    endtask

    integer n;

    initial begin : SUITE
        done = 1'b0;
        pass_count = 0;
        fail_count = 0;

        //-- C1: reset ---------------------------------------------------------------
        step(); step();
        idle_ok("C1 in reset");
        check("C1 in reset: done low", done_o === 1'b0);
        check("C1 control register enable tied low", cntl_reg_enable_o === 1'b0);
        rst_n = 1'b1;
        step();
        idle_ok("C1 after reset");

        //-- C2: read without wait states ---------------------------------------------
        sram_rdata = 16'h1234;
        addr = 26'h000_0001; we = 1'b0; go = 1'b1;
        step();                                         // IDLE -> ACCESS
        go = 1'b0;
        access_ok("C2 read", 1'b0, 26'h000_0001, 2'b11);
        check("C2 done low during the access", done_o === 1'b0);
        step();                                         // ACCESS -> IDLE
        idle_ok("C2 after the access");
        check("C2 done the clock after the access", done_o === 1'b1);
        check("C2 data_o valid with done_o", data_o === 16'h1234);
        step();
        check("C2 done lasts one clock", done_o === 1'b0);
        check("C2 data_o held", data_o === 16'h1234);

        //-- C3: write without wait states, every byte-enable pair ----------------------
        for (n = 0; n < 4; n = n + 1) begin
            addr = 26'h000_0010 + n; we = 1'b1; wdata = 16'h5670 + n; be = n[1:0]; go = 1'b1;
            step();
            go = 1'b0; be = ~be;                        // be_i is latched with go_i
            access_ok($sformatf("C3 write be=%0d", n), 1'b1, 26'h000_0010 + n, n[1:0]);
            check($sformatf("C3 write be=%0d: data on the bus", n), data_io === 16'h5670 + n);
            check($sformatf("C3 write be=%0d: done low during the access", n), done_o === 1'b0);
            step();
            idle_ok($sformatf("C3 write be=%0d after the access", n));
            check($sformatf("C3 write be=%0d: done", n), done_o === 1'b1);
            check($sformatf("C3 write be=%0d: read data unchanged", n), data_o === 16'h1234);
            step();
        end

        //-- C4: read with wait states; the last clock's data is kept -------------------
        sram_rdata = 16'hAAAA;
        addr = 26'h000_0003; we = 1'b0; be = 2'b11; go = 1'b1; wait_in = 1'b1;
        step();                                         // ACCESS, clock 1
        go = 1'b0;
        for (n = 0; n < 3; n = n + 1) begin
            access_ok($sformatf("C4 read, wait clock %0d", n), 1'b0, 26'h000_0003, 2'b11);
            check($sformatf("C4 read, wait clock %0d: done low", n), done_o === 1'b0);
            sram_rdata = 16'hAAA0 + n;
            if (n == 2) begin wait_in = 1'b0; sram_rdata = 16'hBEEF; end
            step();
        end
        idle_ok("C4 after the access");
        check("C4 done after the last access clock", done_o === 1'b1);
        check("C4 data_o is the word of the last access clock", data_o === 16'hBEEF);
        step();

        //-- C5: write with wait states -----------------------------------------------
        addr = 26'h000_0004; we = 1'b1; wdata = 16'h9ABC; be = 2'b11; go = 1'b1; wait_in = 1'b1;
        step();
        go = 1'b0; wdata = 16'h0000;
        for (n = 0; n < 3; n = n + 1) begin               // wait_i high at the end of two clocks: three access clocks
            access_ok($sformatf("C5 write, access clock %0d", n), 1'b1, 26'h000_0004, 2'b11);
            check($sformatf("C5 write, access clock %0d: data held", n), data_io === 16'h9ABC);
            check($sformatf("C5 write, access clock %0d: done low", n), done_o === 1'b0);
            if (n == 2) wait_in = 1'b0;
            step();
        end
        idle_ok("C5 after the access");
        check("C5 done", done_o === 1'b1);
        step();

        //-- C6: back to back --------------------------------------------------------
        sram_rdata = 16'h0F0F;
        addr = 26'h000_0005; we = 1'b0; go = 1'b1;
        step();
        go = 1'b0;
        step();                                         // done_o high, controller idle
        check("C6 first access done", done_o === 1'b1 && data_o === 16'h0F0F);
        addr = 26'h000_0006; we = 1'b1; wdata = 16'h1111; be = 2'b10; go = 1'b1;
        step();
        go = 1'b0;
        access_ok("C6 next access starts at once", 1'b1, 26'h000_0006, 2'b10);
        step();
        check("C6 second access done", done_o === 1'b1);
        step();

        //-- C7: go_i ignored during an access ----------------------------------------
        sram_rdata = 16'h7777;
        addr = 26'h000_0007; we = 1'b0; go = 1'b1; wait_in = 1'b1;
        step();
        addr = 26'h000_0099; we = 1'b1; wdata = 16'hDEAD;       // go_i still high
        step();
        access_ok("C7 request during the access is ignored", 1'b0, 26'h000_0007, 2'b11);
        go = 1'b0; wait_in = 1'b0;
        step();
        idle_ok("C7 after the access");
        check("C7 the first request completes", done_o === 1'b1 && data_o === 16'h7777);
        step();
        idle_ok("C7 no second access");
        check("C7 no second done", done_o === 1'b0);

        //-- C8: a read enables both lanes; clock mirror -------------------------------
        addr = 26'h3FF_FFFF; we = 1'b0; be = 2'b00; go = 1'b1;
        step();
        go = 1'b0;
        access_ok("C8 read with be_i = 00", 1'b0, 26'h3FF_FFFF, 2'b11);
        step();
        @(posedge clk); #0.5;
        check("C8 clock mirror high", clk_o === 1'b1);
        @(negedge clk); #0.5;
        check("C8 clock mirror low", clk_o === 1'b0);

        $display("core: %0d PASS, %0d FAIL", pass_count, fail_count);
        done = 1'b1;
    end

endmodule : core_env


//---------------------------------------------------------------------------------------
// axim_sram environment
//---------------------------------------------------------------------------------------
module axi_env
#(  parameter integer ID         = 0,
    parameter integer D          = 32,      // AXI data width
    parameter integer AWD        = 10,      // SRAM address width (16-bit words)
    parameter integer RANDOM_OPS = 2000,
    parameter integer RW         = 0,       // axim_sram READ_WAIT
    parameter integer WS         = 0,       // axim_sram WRITE_SETUP
    parameter integer WP         = 1,       // axim_sram WRITE_PULSE
    parameter integer WH         = 0        // axim_sram WRITE_HOLD
)  (
    output reg     done,
    output integer pass_count,
    output integer fail_count
);
    localparam integer A         = 32;
    localparam integer BL        = D / 8;             // bytes per beat
    localparam integer HALVES    = D / 16;            // SRAM accesses per beat
    localparam integer WORDS     = 1 << AWD;          // SRAM words
    localparam integer WIN_BYTES = 2 * WORDS;         // window size in bytes
    localparam integer BEATS     = WIN_BYTES / BL;    // beats in the window
    localparam integer ACC       = (1 + RW > WS + WP + WH) ? 1 + RW : WS + WP + WH; // clocks per access
    localparam bit     SHAPED    = (WS > 0) || (WH > 0); // write enable narrower than the access

    reg              clk   = 1'b0;
    reg              rst_n = 1'b0;
    always #5 clk = ~clk;

    // AXI4-Lite master
    reg              awvalid = 1'b0;
    reg  [A-1:0]     awaddr  = '0;
    reg              wvalid  = 1'b0;
    reg  [D-1:0]     wdata   = '0;
    reg  [BL-1:0]    wstrb   = '0;
    reg              bready  = 1'b0;
    reg              arvalid = 1'b0;
    reg  [A-1:0]     araddr  = '0;
    reg              rready  = 1'b0;
    wire             awready, wready, bvalid, arready, rvalid;
    wire [1:0]       bresp, rresp;
    wire [D-1:0]     rdata;

    // SRAM pins
    wire             sclk, sav, scre, sce, soe, swe, slb, sub;
    wire [AWD-1:0]   saddr;
    wire [15:0]      sdata;
    reg              swait = 1'b0;

    axim_sram #(.A(A), .D(D), .ADDR_WIDTH(AWD),
                .READ_WAIT(RW), .WRITE_SETUP(WS), .WRITE_PULSE(WP), .WRITE_HOLD(WH)) u_dut
    (   .i_clk             ( clk     ),
        .i_rst_n           ( rst_n   ),
        .i_s_axi_awvalid   ( awvalid ),
        .o_s_axi_awready   ( awready ),
        .i_s_axi_awaddr    ( awaddr  ),
        .i_s_axi_wvalid    ( wvalid  ),
        .o_s_axi_wready    ( wready  ),
        .i_s_axi_wdata     ( wdata   ),
        .i_s_axi_wstrb     ( wstrb   ),
        .o_s_axi_bvalid    ( bvalid  ),
        .i_s_axi_bready    ( bready  ),
        .o_s_axi_bresp     ( bresp   ),
        .i_s_axi_arvalid   ( arvalid ),
        .o_s_axi_arready   ( arready ),
        .i_s_axi_araddr    ( araddr  ),
        .o_s_axi_rvalid    ( rvalid  ),
        .i_s_axi_rready    ( rready  ),
        .o_s_axi_rdata     ( rdata   ),
        .o_s_axi_rresp     ( rresp   ),
        .clk_o             ( sclk    ),
        .addr_o            ( saddr   ),
        .addr_valid_o      ( sav     ),
        .cntl_reg_enable_o ( scre    ),
        .chip_enable_o     ( sce     ),
        .output_enable_o   ( soe     ),
        .write_en_o        ( swe     ),
        .lower_byte_en_o   ( slb     ),
        .upper_byte_en_o   ( sub     ),
        .data_io           ( sdata   ),
        .wait_i            ( swait   ));

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    string cur_tag = "init";

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] axi%0d (D=%0d, RW=%0d WS=%0d WP=%0d WH=%0d) %s: %s @%t",
                     ID, D, RW, WS, WP, WH, cur_tag, lbl, $realtime);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // SRAM model: byte-enabled writes on the clock edge that ends a write clock, reads
    // driven while chip and output enable are high; wait_i high on wait_pct % of clocks.
    // A read is slow: until it has been presented for RW whole clocks the model drives
    // the inverted word, so a controller that samples too early reads wrong data.
    //-----------------------------------------------------------------------------------
    reg  [15:0]      mem [0:WORDS-1];
    reg  [7:0]       ref_mem [0:WIN_BYTES-1];         // expected contents, by byte address
    integer          wait_pct = 0;
    integer          rd_age   = 0;                    // whole clocks this read has been presented
    reg              m_rd     = 1'b0;
    reg  [AWD-1:0]   m_addr   = '0;

    assign sdata = (sce && soe && !swe) ? ((rd_age >= RW) ? mem[saddr] : ~mem[saddr]) : 16'bz;

    always @(posedge clk) begin : SRAM_AGE
        if (sce === 1'b1 && soe === 1'b1) rd_age <= (m_rd && saddr == m_addr) ? rd_age + 1 : 1;
        else                              rd_age <= 0;
        m_rd   <= (sce === 1'b1 && soe === 1'b1);
        m_addr <= saddr;
    end

    always @(posedge clk) begin : SRAM
        if (sce === 1'b1 && swe === 1'b1) begin
            if (slb) mem[saddr][ 7:0] <= sdata[ 7:0];
            if (sub) mem[saddr][15:8] <= sdata[15:8];
        end
        swait <= ($urandom_range(0, 99) < wait_pct);
    end

    task automatic mem_init();
        integer k;
        reg [15:0] v;
        for (k = 0; k < WORDS; k = k + 1) begin
            v = $urandom;
            mem[k]             = v;
            ref_mem[2 * k]     = v[7:0];
            ref_mem[2 * k + 1] = v[15:8];
        end
    endtask

    function automatic [D-1:0] ref_word(input [A-1:0] a);
        integer i;
        reg [A-1:0] base;
        begin
            base = a & ~(BL - 1);
            for (i = 0; i < BL; i = i + 1) ref_word[8*i +: 8] = ref_mem[base + i];
        end
    endfunction

    task automatic ref_write(input [A-1:0] a, input [D-1:0] d, input [BL-1:0] s);
        integer i;
        reg [A-1:0] base;
        begin
            base = a & ~(BL - 1);
            if (a < WIN_BYTES)
                for (i = 0; i < BL; i = i + 1) if (s[i]) ref_mem[base + i] = d[8*i +: 8];
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Monitors
    //-----------------------------------------------------------------------------------
    integer viol_b     = 0;   // B dropped or changed before accepted
    integer viol_r     = 0;   // R dropped or changed before accepted
    integer viol_resp  = 0;   // B or R without an accepted request
    integer viol_oewe  = 0;   // output and write enable together
    integer viol_idle  = 0;   // an enable without chip enable
    integer viol_hold  = 0;   // address, controls or write data changed during an access
    integer viol_bus   = 0;   // data bus not driven during a write
    integer viol_time  = 0;   // write setup, pulse or hold shorter than set, or byte enables outside the pulse
    integer w_phase = 0, w_setup = 0, w_pulse = 0, w_hold = 0;   // write in progress: 0 setup, 1 pulse, 2 hold
    integer n_aw = 0, n_w = 0, n_b = 0, n_ar = 0, n_r = 0, n_access = 0;
    reg              p_bvalid = 1'b0, p_bready = 1'b0, p_rvalid = 1'b0, p_rready = 1'b0;
    reg  [1:0]       p_bresp  = '0, p_rresp = '0;
    reg  [D-1:0]     p_rdata  = '0;
    reg              p_ce = 1'b0, p_oe = 1'b0, p_we = 1'b0, p_lb = 1'b0, p_ub = 1'b0;
    reg  [AWD-1:0]   p_addr = '0;
    reg  [15:0]      p_data = '0;

    function automatic integer viol_total();
        viol_total = viol_b + viol_r + viol_resp + viol_oewe + viol_idle + viol_hold + viol_bus + viol_time;
    endfunction

    always @(posedge clk or negedge rst_n) begin : MONITOR
        if (!rst_n) begin
            p_bvalid = 1'b0; p_rvalid = 1'b0; p_ce = 1'b0;
            n_aw = 0; n_w = 0; n_b = 0; n_ar = 0; n_r = 0;
        end else begin
            // AXI responses held with their payload until accepted
            if (p_bvalid && !p_bready && (bvalid !== 1'b1 || bresp !== p_bresp)) viol_b = viol_b + 1;
            if (p_rvalid && !p_rready && (rvalid !== 1'b1 || rresp !== p_rresp || rdata !== p_rdata)) viol_r = viol_r + 1;
            if (awvalid && awready) n_aw = n_aw + 1;
            if (wvalid  && wready ) n_w  = n_w  + 1;
            if (arvalid && arready) n_ar = n_ar + 1;
            if (bvalid  && bready ) begin n_b = n_b + 1; if (n_b > n_aw || n_b > n_w) viol_resp = viol_resp + 1; end
            if (rvalid  && rready ) begin n_r = n_r + 1; if (n_r > n_ar)              viol_resp = viol_resp + 1; end
            // SRAM pins
            if (soe === 1'b1 && swe === 1'b1) viol_oewe = viol_oewe + 1;
            if (sce !== 1'b1 && {sav, soe, swe, slb, sub} !== 5'b0) viol_idle = viol_idle + 1;
            if (sce === 1'b1 && p_ce) begin
                if (saddr !== p_addr || soe !== p_oe || (soe !== 1'b1 && sdata !== p_data) ||
                    (!SHAPED && (swe !== p_we || slb !== p_lb || sub !== p_ub)))
                    viol_hold = viol_hold + 1;
            end
            if (sce === 1'b1 && soe !== 1'b1 && ^sdata === 1'bx) viol_bus = viol_bus + 1;
            // Write shape: WS clocks of address and data, one WE pulse of at least WP clocks
            // with the byte enables only inside it, then WH clocks before chip enable drops
            if (sce === 1'b1 && soe !== 1'b1) begin
                if (!p_ce) begin w_phase = 0; w_setup = 0; w_pulse = 0; w_hold = 0; end
                if (swe === 1'b1) begin
                    if (w_phase == 2)                    viol_time = viol_time + 1;
                    if (w_phase == 0 && w_setup < WS)    viol_time = viol_time + 1;
                    w_phase = 1; w_pulse = w_pulse + 1;
                end else begin
                    if (slb === 1'b1 || sub === 1'b1)    viol_time = viol_time + 1;
                    if (w_phase == 0) w_setup = w_setup + 1;
                    else begin w_phase = 2; w_hold = w_hold + 1; end
                end
            end
            if (sce !== 1'b1 && p_ce && p_oe !== 1'b1) begin
                if (w_phase == 0 || w_pulse < WP || w_hold < WH) viol_time = viol_time + 1;
            end
            if (sce === 1'b1 && !p_ce) n_access = n_access + 1;
            p_bvalid = bvalid; p_bready = bready; p_bresp = bresp;
            p_rvalid = rvalid; p_rready = rready; p_rresp = rresp; p_rdata = rdata;
            p_ce = (sce === 1'b1); p_oe = soe; p_we = swe; p_lb = slb; p_ub = sub;
            p_addr = saddr; p_data = sdata;
        end
    end

    //-----------------------------------------------------------------------------------
    // AXI4-Lite master tasks
    //   order 0: AW and W together; 1: AW first, W gap clocks later; 2: W first
    //-----------------------------------------------------------------------------------
    integer cyc = 0;
    always @(posedge clk) cyc = cyc + 1;

    task automatic axi_write(input [A-1:0] a, input [D-1:0] d, input [BL-1:0] s,
                             input integer order, input integer gap, input integer bdelay,
                             output [1:0] resp);
        begin
            fork
                begin : AW_CHANNEL
                    if (order == 2) repeat (gap) @(posedge clk);
                    awaddr  <= a;
                    awvalid <= 1'b1;
                    @(posedge clk);
                    while (awready !== 1'b1) @(posedge clk);
                    awvalid <= 1'b0;
                    awaddr  <= $urandom;
                end
                begin : W_CHANNEL
                    if (order == 1) repeat (gap) @(posedge clk);
                    wdata  <= d;
                    wstrb  <= s;
                    wvalid <= 1'b1;
                    @(posedge clk);
                    while (wready !== 1'b1) @(posedge clk);
                    wvalid <= 1'b0;
                    wdata  <= $urandom;
                end
            join
            repeat (bdelay) @(posedge clk);
            bready <= 1'b1;
            @(posedge clk);
            while (bvalid !== 1'b1) @(posedge clk);
            resp = bresp;
            bready <= 1'b0;
        end
    endtask

    task automatic axi_read(input [A-1:0] a, input integer rdelay,
                            output [D-1:0] d, output [1:0] resp);
        begin
            araddr  <= a;
            arvalid <= 1'b1;
            @(posedge clk);
            while (arready !== 1'b1) @(posedge clk);
            arvalid <= 1'b0;
            araddr  <= $urandom;
            repeat (rdelay) @(posedge clk);
            rready <= 1'b1;
            @(posedge clk);
            while (rvalid !== 1'b1) @(posedge clk);
            d    = rdata;
            resp = rresp;
            rready <= 1'b0;
        end
    endtask

    // Write, then read back and compare with the reference memory
    integer bad_data = 0, bad_resp = 0;

    task automatic write_ref(input [A-1:0] a, input [D-1:0] d, input [BL-1:0] s,
                             input integer order, input integer gap, input integer bdelay);
        reg [1:0] resp;
        begin
            axi_write(a, d, s, order, gap, bdelay, resp);
            if (resp !== ((a < WIN_BYTES) ? 2'b00 : 2'b10)) bad_resp = bad_resp + 1;
            ref_write(a, d, s);
        end
    endtask

    task automatic read_ref(input [A-1:0] a, input integer rdelay);
        reg [D-1:0] d;
        reg [1:0]   resp;
        begin
            axi_read(a, rdelay, d, resp);
            if (a < WIN_BYTES) begin
                if (resp !== 2'b00)     bad_resp = bad_resp + 1;
                if (d !== ref_word(a))  bad_data = bad_data + 1;
            end else begin
                if (resp !== 2'b10)     bad_resp = bad_resp + 1;
                if (d !== '0)           bad_data = bad_data + 1;
            end
        end
    endtask

    function automatic integer halves_with_strobes(input [BL-1:0] s);
        integer k;
        begin
            halves_with_strobes = 0;
            for (k = 0; k < HALVES; k = k + 1) if (s[2*k +: 2] != 2'b00) halves_with_strobes = halves_with_strobes + 1;
        end
    endfunction

    function automatic [A-1:0] rand_word_addr(input integer pct_oor);
        reg [A-1:0] a;
        begin
            if ($urandom_range(0, 99) < pct_oor) a = WIN_BYTES + $urandom_range(0, 4 * WIN_BYTES);
            else                                  a = $urandom_range(0, WIN_BYTES - 1);
            if ($urandom_range(0, 19) == 0)       a = {A{1'b1}};
            rand_word_addr = a & ~(BL - 1);
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    integer i, k, s, n0, v0, d0, r0, max_lat, t0, reads_done;
    integer exp_access, g, early, n_got;
    bit          aw_pend, w_pend, ar_pend;
    reg [A-1:0]  a, a2;
    reg [D-1:0]  d, d2, bg;
    reg [D-1:0]  got [0:1];
    reg [1:0]    got_resp [0:1];
    reg [BL-1:0] st;
    reg [1:0]    resp;
    bit          writer_done;

    initial begin : SUITE
        done = 1'b0;
        pass_count = 0;
        fail_count = 0;
        mem_init();

        //-- A1: reset -----------------------------------------------------------------
        cur_tag = "A1 reset";
        repeat (3) @(posedge clk);
        #1;
        check("BVALID and RVALID low in reset", bvalid === 1'b0 && rvalid === 1'b0);
        check("SRAM idle in reset", sce === 1'b0 && soe === 1'b0 && swe === 1'b0 && sdata === 16'bz);
        @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);
        #1;
        check("AWREADY, WREADY, ARREADY high after reset", awready === 1'b1 && wready === 1'b1 && arready === 1'b1);
        check("control register enable tied low", scre === 1'b0);

        //-- A2: every strobe pattern ---------------------------------------------------
        cur_tag = "A2 strobes";
        bad_data = 0; bad_resp = 0;
        for (s = 0; s < (1 << BL); s = s + 1) begin
            a  = (s % 64) * BL;
            bg = {(D / 16) {16'h5AA5}} ^ s;
            d  = {(D / 32 + 1) {$urandom}};
            write_ref(a, bg, {BL{1'b1}}, 0, 0, 0);
            n0 = n_access;
            write_ref(a, d, s[BL-1:0], 0, 0, 0);
            if (n_access - n0 != halves_with_strobes(s[BL-1:0])) begin
                bad_data = bad_data + 1;
                $display("[FAIL] axi%0d A2: strobes %b made %0d SRAM accesses, expected %0d", ID, s[BL-1:0], n_access - n0, halves_with_strobes(s[BL-1:0]));
            end
            n0 = n_access;
            read_ref(a, 0);
            if (n_access - n0 != HALVES) bad_data = bad_data + 1;
        end
        check("only the strobed bytes change; one access per strobed half", bad_data == 0);
        check("OKAY responses", bad_resp == 0);

        //-- A3: channel order and late response acceptance ----------------------------
        cur_tag = "A3 channel order";
        bad_data = 0; bad_resp = 0;
        for (i = 0; i < 24; i = i + 1) begin
            a = (100 + i) * BL;
            write_ref(a, {(D / 32 + 1) {$urandom}}, {BL{1'b1}}, i % 3, 1 + (i / 3) % 3, i % 4);
            read_ref(a, (i + 1) % 4);
        end
        check("AW first, W first or together; B and R accepted late", bad_data == 0 && bad_resp == 0);

        //-- A4: window edge -----------------------------------------------------------
        cur_tag = "A4 window edge";
        bad_data = 0; bad_resp = 0;
        write_ref(WIN_BYTES - BL, {(D / 32 + 1) {32'h1357_9BDF}}, {BL{1'b1}}, 0, 0, 0);
        read_ref (WIN_BYTES - BL, 0);
        check("last word of the window: OKAY", bad_data == 0 && bad_resp == 0);
        n0 = n_access;
        write_ref(WIN_BYTES,       {D{1'b1}}, {BL{1'b1}}, 0, 0, 0);
        write_ref({A{1'b1}} & ~(BL - 1), {D{1'b1}}, {BL{1'b1}}, 1, 2, 1);
        read_ref (WIN_BYTES, 0);
        read_ref ({A{1'b1}} & ~(BL - 1), 2);
        check("beyond the window: SLVERR, RDATA 0", bad_data == 0 && bad_resp == 0);
        check("beyond the window: no SRAM access", n_access == n0);
        read_ref (0, 0);
        read_ref (WIN_BYTES - BL, 0);
        check("memory unchanged by the rejected writes", bad_data == 0);

        //-- A5: low address bits ignored ------------------------------------------------
        if (BL > 1) begin
            cur_tag = "A5 unaligned address";
            bad_data = 0; bad_resp = 0;
            d = {(D / 32 + 1) {32'hC0DE_F00D}};
            axi_write(200 * BL + BL - 1, d, {BL{1'b1}}, 0, 0, 0, resp);
            ref_write(200 * BL, d, {BL{1'b1}});
            check("write OKAY", resp === 2'b00);
            read_ref(200 * BL + 1, 0);
            read_ref(200 * BL, 0);
            check("the beat containing the address is accessed", bad_data == 0 && bad_resp == 0);
        end

        //-- A6: a writer and a reader at once -------------------------------------------
        cur_tag = "A6 concurrent";
        bad_data = 0; bad_resp = 0; max_lat = 0; reads_done = 0; writer_done = 1'b0;
        fork
            begin : WRITER
                for (k = 0; k < 40; k = k + 1)
                    write_ref((BEATS / 4 + k) * BL, {(D / 32 + 1) {$urandom}}, {BL{1'b1}}, 0, 0, 0);
                writer_done = 1'b1;
            end
            begin : READER
                repeat (5) @(posedge clk);
                while (!writer_done) begin
                    t0 = cyc;
                    read_ref((BEATS / 2 + reads_done % 50) * BL, 0);
                    if (cyc - t0 > max_lat) max_lat = cyc - t0;
                    reads_done = reads_done + 1;
                end
            end
        join
        for (k = 0; k < 40; k = k + 1) read_ref((BEATS / 4 + k) * BL, 0);
        check("both regions read back correctly", bad_data == 0 && bad_resp == 0);
        check("reads complete while writes are waiting", reads_done >= 10);
        check($sformatf("read latency bounded (worst %0d clocks)", max_lat), max_lat <= (4 + 2 * ACC) * HALVES + 16);

        //-- A7: random traffic ------------------------------------------------------------
        cur_tag = "A7 random";
        bad_data = 0; bad_resp = 0;
        wait_pct = 30;
        n0 = n_access; exp_access = 0;
        for (i = 0; i < RANDOM_OPS; i = i + 1) begin
            a  = rand_word_addr(10);
            st = $urandom;
            if ($urandom_range(0, 9) == 0) st = '0;
            if ($urandom_range(0, 1)) begin
                write_ref(a, {(D / 32 + 1) {$urandom}}, st, $urandom_range(0, 2), $urandom_range(1, 3), $urandom_range(0, 3));
                if (a < WIN_BYTES) exp_access = exp_access + halves_with_strobes(st);
            end else begin
                read_ref(a, $urandom_range(0, 3));
                if (a < WIN_BYTES) exp_access = exp_access + HALVES;
            end
        end
        wait_pct = 0;
        check("read data matches the reference", bad_data == 0);
        check("responses: OKAY in the window, SLVERR beyond", bad_resp == 0);
        check($sformatf("SRAM accesses: %0d, expected %0d", n_access - n0, exp_access), n_access - n0 == exp_access);

        //-- A9: requests presented while a response is held back -------------------------
        cur_tag = "A9 requests behind a response";
        a  = (3 * BEATS / 4) * BL;     d  = {(D / 32 + 1) {32'h1111_2222}};
        a2 = (3 * BEATS / 4 + 1) * BL; d2 = {(D / 32 + 1) {32'h3333_4444}};
        // Write 1, then write 2 at once (W2 arrives while write 1 is still running); B1 held back
        @(posedge clk);
        awaddr <= a; wdata <= d; wstrb <= {BL{1'b1}}; awvalid <= 1'b1; wvalid <= 1'b1;
        @(posedge clk);
        check("write 1 accepted", awready === 1'b1 && wready === 1'b1);
        awaddr <= a2; wdata <= d2;
        early = 0;
        repeat ((2 + 2 * ACC) * HALVES + 12) begin
            @(posedge clk);
            if (awready === 1'b1 || wready === 1'b1) early = early + 1;
        end
        check("write 2 waits while write 1 is held", early == 0);
        check("B1 raised", bvalid === 1'b1);
        bready <= 1'b1;
        aw_pend = 1'b1; w_pend = 1'b1; n_got = 0; g = 0;
        while ((aw_pend || w_pend || n_got < 2) && g < 200) begin
            @(posedge clk);
            if (aw_pend && awready === 1'b1) begin aw_pend = 1'b0; awvalid <= 1'b0; end
            if (w_pend  && wready  === 1'b1) begin w_pend  = 1'b0; wvalid  <= 1'b0; end
            if (bvalid === 1'b1) begin
                if (n_got < 2) got_resp[n_got] = bresp;
                n_got = n_got + 1;
            end
            g = g + 1;
        end
        bready <= 1'b0;
        check("write 2 accepted after B1, two OKAY responses",
              !aw_pend && !w_pend && n_got == 2 && got_resp[0] === 2'b00 && got_resp[1] === 2'b00);
        ref_write(a, d, {BL{1'b1}});
        ref_write(a2, d2, {BL{1'b1}});
        // Read 1, then read 2 at once; R1 held back
        @(posedge clk);
        araddr <= a; arvalid <= 1'b1;
        @(posedge clk);
        check("read 1 accepted", arready === 1'b1);
        araddr <= a2;
        early = 0;
        repeat ((2 + 2 * ACC) * HALVES + 12) begin
            @(posedge clk);
            if (arready === 1'b1) early = early + 1;
        end
        check("read 2 waits while R1 is held", early == 0);
        rready <= 1'b1;
        ar_pend = 1'b1; n_got = 0; g = 0;
        while ((ar_pend || n_got < 2) && g < 200) begin
            @(posedge clk);
            if (ar_pend && arready === 1'b1) begin ar_pend = 1'b0; arvalid <= 1'b0; end
            if (rvalid === 1'b1) begin
                if (n_got < 2) begin got[n_got] = rdata; got_resp[n_got] = rresp; end
                n_got = n_got + 1;
            end
            g = g + 1;
        end
        rready <= 1'b0;
        check("read 2 accepted after R1, two responses", !ar_pend && n_got == 2);
        check("R1 and R2 return writes 1 and 2", got[0] === d && got[1] === d2 &&
                                                got_resp[0] === 2'b00 && got_resp[1] === 2'b00);

        //-- A8: reset during a stalled access ----------------------------------------------
        cur_tag = "A8 reset";
        wait_pct = 100;
        @(posedge clk);
        araddr <= 16 * BL; arvalid <= 1'b1;
        repeat (8) @(posedge clk);
        #1;
        check("access held open by wait_i", sce === 1'b1 && soe === 1'b1 && rvalid === 1'b0);
        rst_n = 1'b0;
        #1;
        check("reset: SRAM idle", sce === 1'b0 && sdata === 16'bz);
        check("reset: no response", bvalid === 1'b0 && rvalid === 1'b0);
        arvalid <= 1'b0;
        wait_pct = 0;
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        bad_data = 0; bad_resp = 0;
        write_ref(16 * BL, {(D / 32 + 1) {32'hA5A5_0F0F}}, {BL{1'b1}}, 0, 0, 0);
        read_ref (16 * BL, 0);
        check("traffic resumes after reset", bad_data == 0 && bad_resp == 0);

        //-- Totals ---------------------------------------------------------------------
        cur_tag = "totals";
        check("B held with BRESP until accepted", viol_b == 0);
        check("R held with RDATA and RRESP until accepted", viol_r == 0);
        check("no response without an accepted request", viol_resp == 0);
        check("output and write enable never together", viol_oewe == 0);
        check("no enable without chip enable", viol_idle == 0);
        check("address, controls and write data held during an access", viol_hold == 0);
        check("data bus driven during writes", viol_bus == 0);
        check("write setup, pulse and hold as set; byte enables only in the pulse", viol_time == 0);
        $display("axi%0d (D=%0d, %0d-word SRAM): %0d SRAM accesses, %0d PASS, %0d FAIL",
                 ID, D, WORDS, n_access, pass_count, fail_count);
        done = 1'b1;
    end

endmodule : axi_env


//---------------------------------------------------------------------------------------
// Top
//---------------------------------------------------------------------------------------
module axim_sram_tb;

    wire    d0, d1, d2, d3, d4, d5;
    integer pp0, pf0, pp1, pf1, pp2, pf2, pp3, pf3, pp4, pf4, pp5, pf5;

    core_env                                             u_core  (.done(d0), .pass_count(pp0), .fail_count(pf0));
    axi_env #(.ID(1), .D(32), .AWD(10), .RANDOM_OPS(3000)) u_axi32 (.done(d1), .pass_count(pp1), .fail_count(pf1));
    axi_env #(.ID(2), .D(16), .AWD(10), .RANDOM_OPS(2000)) u_axi16 (.done(d2), .pass_count(pp2), .fail_count(pf2));
    axi_env #(.ID(3), .D(64), .AWD(10), .RANDOM_OPS(2000)) u_axi64 (.done(d3), .pass_count(pp3), .fail_count(pf3));
    // IADTM_1000's timing: one read wait clock; one setup, pulse and hold clock per write
    axi_env #(.ID(4), .D(32), .AWD(10), .RANDOM_OPS(2000), .RW(1), .WS(1), .WP(1), .WH(1))
                                                           u_axi32t (.done(d4), .pass_count(pp4), .fail_count(pf4));
    // Longer phases, so every counter runs past one
    axi_env #(.ID(5), .D(16), .AWD(10), .RANDOM_OPS(1000), .RW(2), .WS(2), .WP(3), .WH(2))
                                                           u_axi16t (.done(d5), .pass_count(pp5), .fail_count(pf5));

    initial begin : FINISH
        wait (d0 === 1'b1 && d1 === 1'b1 && d2 === 1'b1 && d3 === 1'b1 && d4 === 1'b1 && d5 === 1'b1);
        #100;
        $display("SUMMARY: %0d PASS, %0d FAIL", pp0 + pp1 + pp2 + pp3 + pp4 + pp5, pf0 + pf1 + pf2 + pf3 + pf4 + pf5);
        if (pf0 + pf1 + pf2 + pf3 + pf4 + pf5 == 0) $display("[TEST] PASSED");
        else                            $display("[TEST] FAILED");
        $finish;
    end

    initial begin : WATCHDOG
        #20_000_000;
        $display("[FAIL] watchdog: simulation did not finish");
        $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_sram_tb
`default_nettype wire
