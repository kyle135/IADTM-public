// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps
//-----------------------------------------------------------------------------
// simple_dual_port_memory_tb - directed self-checking TB.
// DUT1 (u_dut):        SYNC_READ=1, RESET_RDAT=0 — registered read, no reset.
// DUT2 (u_dut_comb):   SYNC_READ=0                — combinational read.
// DUT3 (u_dut_rst):    SYNC_READ=1, RESET_RDAT=1 — registered read with sync reset.
// DUT4 (u_dut_init):   SYNC_READ=1, MEM_INIT_FILE — preloaded via $readmemh.
// Clock: 100 MHz (10 ns period). Drive signals at negedge to avoid races.
//
// Tests:
//   T1: Write 8 entries; read each back (SYNC_READ=1).
//   T2: Overwrite 3 entries and verify new values (SYNC_READ=1).
//   T3: Read-enable=0 holds output (SYNC_READ=1).
//   T4: Single write-then-read at a different address (SYNC_READ=1).
//   T5: Write then read combinationally (SYNC_READ=0).
//   T6: SYNC_READ=0 address change reflected immediately.
//   T7: Byte-enable write merges only the strobed lanes (i_wstrb < all-ones).
//   T8: RESET_RDAT=1, i_rst_n=0 clears o_rdat to zero synchronously.
//   T9: MEM_INIT_FILE preloads memory contents at elaboration.
//
// sdp_env (eight configurations, random traffic against a flat-bit reference model plus
// directed layout checks) covers the optional features:
//   e0: D=32 registered, READ_STRB + INJECT_PORT        e1: D=32 combinational read, both
//   e2: DW=32 / DR=8   (narrow read)                    e3: DW=8  / DR=32 (wide read)
//   e4: DW=32 / DR=16  combinational read               e5: DW=16 / DR=64, RESET_RDAT
//   e6: DW=9  / DR=36  (non-byte widths)                e7: DW=64 / DR=8   combinational read
//   Checked every clock: registered / combinational read data against the model (read-first on
//   a same-address read and write), asymmetric layout (lowest narrow word in the LSBs), write and
//   read byte enables, error-injection mask (stored data unchanged), RESET_RDAT, and the
//   read-enable hold.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps

module sdp_env
#(  parameter integer ID          = 0,
    parameter integer N           = 32,
    parameter integer DW          = 32,
    parameter integer DR          = 32,
    parameter integer REGISTERED  = 1,
    parameter integer RESET_RDAT  = 0,
    parameter integer READ_STRB   = 0,
    parameter integer INJECT_PORT = 0,
    parameter integer CYCLES      = 6000
)  (
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    localparam integer A    = $clog2(N);
    localparam integer NR   = (N * DW) / DR;
    localparam integer AR   = (DW == DR) ? A : $clog2(NR);
    localparam integer B    = (DW + 7) / 8;
    localparam integer RB   = (DR + 7) / 8;
    localparam integer DM   = (DW < DR) ? DW : DR;
    localparam integer BYTEWISE = ((DM % 8) == 0) ? 1 : 0;

    reg              clk   = 1'b0;
    reg              rst_n = 1'b1;
    reg  [A-1:0]     wadr  = '0;
    reg              wena  = 1'b0;
    reg  [B-1:0]     wstrb = {B{1'b1}};
    reg  [DW-1:0]    wdat  = '0;
    reg  [AR-1:0]    radr  = '0;
    reg              rena  = 1'b0;
    reg  [RB-1:0]    rstrb = {RB{1'b1}};
    reg  [DR-1:0]    einj  = '0;
    wire [DR-1:0]    rdat;

    always #5 clk = ~clk;

    simple_dual_port_memory
    #(  .N(N), .A(A), .DW(DW), .DR(DR), .REGISTERED(REGISTERED), .RESET_RDAT(RESET_RDAT),
        .READ_STRB(READ_STRB), .INJECT_PORT(INJECT_PORT))
    u_dut
    (   .i_clk(clk), .i_rst_n(rst_n),
        .i_wadr(wadr), .i_wena(wena), .i_wstrb(wstrb), .i_wdat(wdat),
        .i_radr(radr), .i_rena(rena), .i_rstrb(rstrb), .i_einj_mask(einj),
        .o_rdat(rdat));

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] sdp env%0d: %s @%t", ID, lbl, $realtime);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Reference model: one flat bit array. The write word sits at bit wadr*DW, the read
    // word at bit radr*DR, bit 0 first (so the lowest narrow word is the LSBs).
    //-----------------------------------------------------------------------------------
    reg          ref_flat [0:N*DW-1];
    reg [DR-1:0] exp_rdat = {DR{1'bx}};

    function automatic [DR-1:0] ref_read(input integer a);
        integer i;
        begin
            for (i = 0; i < DR; i = i + 1) ref_read[i] = ref_flat[a * DR + i];
        end
    endfunction

    function automatic [DR-1:0] shape_m(input [DR-1:0] d, input [RB-1:0] st, input [DR-1:0] inj);
        reg [DR-1:0] x;
        integer i;
        begin
            x = d;
            if (INJECT_PORT != 0) x = x ^ inj;
            if (READ_STRB != 0)
                for (i = 0; i < DR; i = i + 1)
                    if (!st[i / 8]) x[i] = 1'b0;
            shape_m = x;
        end
    endfunction

    task automatic ref_write(input integer a, input [B-1:0] st, input [DW-1:0] d);
        integer b, i;
        begin
            if (BYTEWISE != 0) begin
                for (b = 0; b < B; b = b + 1)
                    if (st[b])
                        for (i = 0; i < 8; i = i + 1)
                            ref_flat[a * DW + b * 8 + i] = d[b * 8 + i];
            end else if (st[0]) begin
                for (i = 0; i < DW; i = i + 1) ref_flat[a * DW + i] = d[i];
            end
        end
    endtask

    integer cmp_n = 0;

    always @(posedge clk) begin : MODEL
        if (REGISTERED != 0) begin
            if (RESET_RDAT != 0 && !rst_n)  exp_rdat = {DR{1'b0}};
            else if (rena)                  exp_rdat = shape_m(ref_read(radr), rstrb, einj);
        end
        if (wena) ref_write(wadr, wstrb, wdat);
        #1;
        if (cmp_n > 1) begin
            if (REGISTERED != 0) begin
                if (rdat !== exp_rdat) begin
                    fail_count = fail_count + 1;
                    if (fail_count < 6) $display("[FAIL] sdp env%0d: o_rdat=%h expected %h @%t", ID, rdat, exp_rdat, $realtime);
                end else pass_count = pass_count + 1;
            end else begin
                if (rdat !== shape_m(ref_read(radr), rstrb, einj)) begin
                    fail_count = fail_count + 1;
                    if (fail_count < 6) $display("[FAIL] sdp env%0d: comb o_rdat=%h expected %h @%t", ID, rdat,
                                                 shape_m(ref_read(radr), rstrb, einj), $realtime);
                end else pass_count = pass_count + 1;
            end
        end
        cmp_n = cmp_n + 1;
    end

    //-----------------------------------------------------------------------------------
    // Random driver (negedge)
    //-----------------------------------------------------------------------------------
    bit rand_en = 1'b0;

    always @(negedge clk) begin : DRIVER
        if (rand_en) begin
            wena  = ($urandom_range(0, 99) < 50);
            wadr  = $urandom_range(0, N - 1);
            wdat  = {$urandom, $urandom};
            wstrb = (($urandom_range(0, 3) != 0) && (BYTEWISE != 0)) ? {B{1'b1}} : $urandom;
            rena  = ($urandom_range(0, 99) < 70);
            radr  = $urandom_range(0, NR - 1);
            rstrb = $urandom;
            einj  = ($urandom_range(0, 1) != 0) ? (DR'(1) << $urandom_range(0, DR - 1)) : {$urandom, $urandom};
            if (RESET_RDAT != 0) rst_n = ($urandom_range(0, 99) >= 6);
        end
    end

    //-----------------------------------------------------------------------------------
    // Directed layout checks
    //-----------------------------------------------------------------------------------
    task automatic dwrite(input integer a, input [DW-1:0] d);
        begin
            @(negedge clk);
            wadr = a; wdat = d; wstrb = {B{1'b1}}; wena = 1'b1;
            @(negedge clk);
            wena = 1'b0;
        end
    endtask

    task automatic dread(input integer a, input [RB-1:0] st, input [DR-1:0] inj, output [DR-1:0] q);
        begin
            @(negedge clk);
            radr = a; rena = 1'b1; rstrb = st; einj = inj;
            if (REGISTERED != 0) begin @(posedge clk); #2; end
            else #2;
            q = rdat;
            @(negedge clk);
            rena = 1'b0; rstrb = {RB{1'b1}}; einj = {DR{1'b0}};
        end
    endtask

    reg [DR-1:0] q;
    reg [DW-1:0] word;
    reg [DR-1:0] piece;
    integer      k, ratio, bad;

    initial begin : SUITE
        done = 1'b0;
        pass_count = 0;
        fail_count = 0;
        for (k = 0; k < N * DW; k = k + 1) ref_flat[k] = 1'b0;
        repeat (4) @(posedge clk);

        // Layout: the lowest narrow word is the least significant part of the wide word
        if (DW > DR) begin
            ratio = DW / DR;
            word  = {$urandom, $urandom};
            dwrite(3, word);
            bad = 0;
            for (k = 0; k < ratio; k = k + 1) begin
                dread(3 * ratio + k, {RB{1'b1}}, {DR{1'b0}}, q);
                piece = word >> (k * DR);
                if (q !== piece) bad = bad + 1;
            end
            check("wide write read back as narrow words, lowest address in the LSBs", bad == 0);
        end else if (DW < DR) begin
            ratio = DR / DW;
            begin : ASSEMBLE
                reg [DR-1:0] expv;
                reg [DW-1:0] w [0:63];
                for (k = 0; k < ratio; k = k + 1) begin
                    w[k] = {$urandom, $urandom};
                    dwrite(2 * ratio + k, w[k]);
                end
                expv = 0;
                for (k = 0; k < ratio; k = k + 1) expv = expv | (DR'(w[k]) << (k * DW));
                dread(2, {RB{1'b1}}, {DR{1'b0}}, q);
                check("narrow writes read back as one wide word, lowest address in the LSBs", q === expv);
            end
        end else begin
            word = {$urandom, $urandom};
            dwrite(5, word);
            dread(5, {RB{1'b1}}, {DR{1'b0}}, q);
            check("whole word write and read", q === word);
        end

        // Read byte enables: a disabled byte reads zero, the array is untouched
        if (READ_STRB != 0) begin
            dread(0, {RB{1'b1}}, {DR{1'b0}}, q);
            begin : RS
                reg [DR-1:0] full;
                reg [DR-1:0] expv;
                reg [RB-1:0] st;
                integer i;
                full = q;
                st   = {RB{1'b1}};
                st[0] = 1'b0;
                dread(0, st, {DR{1'b0}}, q);
                expv = full;
                for (i = 0; i < DR; i = i + 1) if (i / 8 == 0) expv[i] = 1'b0;
                check("byte 0 disabled reads zero, the other bytes unchanged", q === expv);
                dread(0, {RB{1'b0}}, {DR{1'b0}}, q);
                check("all bytes disabled read zero", q === {DR{1'b0}});
                dread(0, {RB{1'b1}}, {DR{1'b0}}, q);
                check("the stored data is unchanged by a masked read", q === full);
            end
        end

        // Error injection: XOR on the read, the array is untouched
        if (INJECT_PORT != 0) begin
            begin : INJ
                reg [DR-1:0] full;
                reg [DR-1:0] m;
                dread(0, {RB{1'b1}}, {DR{1'b0}}, q);
                full = q;
                m = {DR{1'b0}};
                m[DR - 1] = 1'b1;
                m[0] = 1'b1;
                dread(0, {RB{1'b1}}, m, q);
                check("injection mask flips the masked bits", q === (full ^ m));
                dread(0, {RB{1'b1}}, {DR{1'b0}}, q);
                check("the stored data is unchanged by an injected read", q === full);
            end
        end

        // Random traffic
        rand_en = 1'b1;
        repeat (CYCLES) @(posedge clk);
        rand_en = 1'b0;
        @(negedge clk);
        wena = 1'b0;
        rena = 1'b0;
        repeat (4) @(posedge clk);
        $display("sdp env%0d (DW=%0d DR=%0d REG=%0d RST=%0d RSTRB=%0d INJ=%0d): %0d PASS, %0d FAIL",
                 ID, DW, DR, REGISTERED, RESET_RDAT, READ_STRB, INJECT_PORT, pass_count, fail_count);
        done = 1'b1;
    end

endmodule : sdp_env

module simple_dual_port_memory_tb;

    localparam integer D  = 32;
    localparam integer N  = 1024;
    localparam integer AW = 10;   // $clog2(1024) = 10
    localparam integer B  = (D + 7) / 8;

    reg             clk     = 1'b0;
    reg             rst_n    = 1'b1;
    reg  [AW-1:0]   i_wadr  = {AW{1'b0}};
    reg             i_wena  = 1'b0;
    reg  [B-1:0]    i_wstrb = {B{1'b1}};
    reg  [D-1:0]    i_wdat  = {D{1'b0}};
    reg  [AW-1:0]   i_radr  = {AW{1'b0}};
    reg             i_rena  = 1'b0;
    wire [D-1:0]    o_rdat;

    // ---- DUT 2: SYNC_READ=0 (combinational read) ----
    reg  [AW-1:0]   i_wadr_c  = {AW{1'b0}};
    reg             i_wena_c  = 1'b0;
    reg  [B-1:0]    i_wstrb_c = {B{1'b1}};
    reg  [D-1:0]    i_wdat_c  = {D{1'b0}};
    reg  [AW-1:0]   i_radr_c  = {AW{1'b0}};
    wire [D-1:0]    o_rdat_c;

    // ---- DUT 3: RESET_RDAT=1 (registered read with sync reset) ----
    reg             rst_n_r    = 1'b1;
    reg  [AW-1:0]   i_wadr_r  = {AW{1'b0}};
    reg             i_wena_r  = 1'b0;
    reg  [B-1:0]    i_wstrb_r = {B{1'b1}};
    reg  [D-1:0]    i_wdat_r  = {D{1'b0}};
    reg  [AW-1:0]   i_radr_r  = {AW{1'b0}};
    reg             i_rena_r  = 1'b0;
    wire [D-1:0]    o_rdat_r;

    // ---- DUT 4: MEM_INIT_FILE preloaded ----
    reg  [AW-1:0]   i_radr_i  = {AW{1'b0}};
    reg             i_rena_i  = 1'b0;
    wire [D-1:0]    o_rdat_i;

    simple_dual_port_memory #(
        .D(D), .N(N), .REGISTERED(0)
    ) u_dut_comb (
        .i_clk   ( clk      ),
        .i_rst_n  ( 1'b1     ),     // unused (SYNC_READ=0 ignores it)
        .i_wadr  ( i_wadr_c ),
        .i_wena  ( i_wena_c ),
        .i_wstrb ( i_wstrb_c),
        .i_wdat  ( i_wdat_c ),
        .i_radr  ( i_radr_c ),
        .i_rena  ( 1'b0     ),
        .i_rstrb ( {B{1'b1}}),
        .i_einj_mask( {D{1'b0}} ),
        .o_rdat  ( o_rdat_c )
    );

    simple_dual_port_memory #(
        .D(D), .N(N), .REGISTERED(1)
    ) u_dut (
        .i_clk   ( clk    ),
        .i_rst_n  ( 1'b1   ),       // unused (RESET_RDAT=0 default)
        .i_wadr  ( i_wadr ),
        .i_wena  ( i_wena ),
        .i_wstrb ( i_wstrb),
        .i_wdat  ( i_wdat ),
        .i_radr  ( i_radr ),
        .i_rena  ( i_rena ),
        .i_rstrb ( {B{1'b1}}),
        .i_einj_mask( {D{1'b0}} ),
        .o_rdat  ( o_rdat )
    );

    simple_dual_port_memory #(
        .D(D), .N(N), .REGISTERED(1), .RESET_RDAT(1)
    ) u_dut_rst (
        .i_clk   ( clk      ),
        .i_rst_n  ( rst_n_r   ),
        .i_wadr  ( i_wadr_r ),
        .i_wena  ( i_wena_r ),
        .i_wstrb ( i_wstrb_r),
        .i_wdat  ( i_wdat_r ),
        .i_radr  ( i_radr_r ),
        .i_rena  ( i_rena_r ),
        .i_rstrb ( {B{1'b1}}),
        .i_einj_mask( {D{1'b0}} ),
        .o_rdat  ( o_rdat_r )
    );

    simple_dual_port_memory #(
        .D(D), .N(N), .REGISTERED(1),
        .MEM_INIT_FILE("hvl/simple_dual_port_memory_init.hex")
    ) u_dut_init (
        .i_clk   ( clk      ),
        .i_rst_n  ( 1'b1     ),
        .i_wadr  ( {AW{1'b0}}),
        .i_wena  ( 1'b0     ),     // no writes — read-only verification of init
        .i_wstrb ( {B{1'b0}}),
        .i_wdat  ( {D{1'b0}}),
        .i_radr  ( i_radr_i ),
        .i_rena  ( i_rena_i ),
        .i_rstrb ( {B{1'b1}}),
        .i_einj_mask( {D{1'b0}} ),
        .o_rdat  ( o_rdat_i )
    );

    integer pass_count = 0;
    integer fail_count = 0;

    wire [7:0] env_d;
    integer ep0, ef0, ep1, ef1, ep2, ef2, ep3, ef3, ep4, ef4, ep5, ef5, ep6, ef6, ep7, ef7;
    wire env_done = &env_d;
    wire [31:0] env_pass = ep0 + ep1 + ep2 + ep3 + ep4 + ep5 + ep6 + ep7;
    wire [31:0] env_fail = ef0 + ef1 + ef2 + ef3 + ef4 + ef5 + ef6 + ef7;

    sdp_env #(.ID(0), .DW(32), .DR(32), .REGISTERED(1), .READ_STRB(1), .INJECT_PORT(1))
        u_e0 (.done(env_d[0]), .pass_count(ep0), .fail_count(ef0));
    sdp_env #(.ID(1), .DW(32), .DR(32), .REGISTERED(0), .READ_STRB(1), .INJECT_PORT(1))
        u_e1 (.done(env_d[1]), .pass_count(ep1), .fail_count(ef1));
    sdp_env #(.ID(2), .DW(32), .DR(8),  .REGISTERED(1), .READ_STRB(1), .INJECT_PORT(1))
        u_e2 (.done(env_d[2]), .pass_count(ep2), .fail_count(ef2));
    sdp_env #(.ID(3), .DW(8),  .DR(32), .REGISTERED(1), .READ_STRB(1), .INJECT_PORT(1))
        u_e3 (.done(env_d[3]), .pass_count(ep3), .fail_count(ef3));
    sdp_env #(.ID(4), .DW(32), .DR(16), .REGISTERED(0), .READ_STRB(0), .INJECT_PORT(1))
        u_e4 (.done(env_d[4]), .pass_count(ep4), .fail_count(ef4));
    sdp_env #(.ID(5), .DW(16), .DR(64), .REGISTERED(1), .RESET_RDAT(1), .READ_STRB(1), .INJECT_PORT(0))
        u_e5 (.done(env_d[5]), .pass_count(ep5), .fail_count(ef5));
    sdp_env #(.ID(6), .DW(9),  .DR(36), .REGISTERED(1), .READ_STRB(1), .INJECT_PORT(1))
        u_e6 (.done(env_d[6]), .pass_count(ep6), .fail_count(ef6));
    sdp_env #(.ID(7), .DW(64), .DR(8),  .REGISTERED(0), .READ_STRB(1), .INJECT_PORT(0), .N(16))
        u_e7 (.done(env_d[7]), .pass_count(ep7), .fail_count(ef7));

    initial forever #5 clk = ~clk;

    initial begin
        repeat(200000) @(posedge clk);
        $display("[TIMEOUT] @%0t", $realtime);
        $finish;
    end

    task check_eq;
        input [63:0] tnum;
        input [D-1:0] got;
        input [D-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] T%0d: got=0x%08h  exp=0x%08h", tnum, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] T%0d: 0x%08h", tnum, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // Drive at negedge so signals are stable well before the next posedge
    task drive_write;
        input [AW-1:0] addr;
        input [D-1:0]  data;
        input [B-1:0]  strb;
        begin
            @(negedge clk);
            i_wadr  = addr;
            i_wdat  = data;
            i_wstrb = strb;
            i_wena  = 1'b1;
            @(posedge clk);  // DUT captures on this posedge
        end
    endtask

    task drive_read;
        input [AW-1:0] addr;
        begin
            @(negedge clk);
            i_radr = addr;
            i_rena = 1'b1;
            @(posedge clk);  // DUT captures on this posedge, o_rdat NBA fires
            @(negedge clk);
            i_rena = 1'b0;
            @(posedge clk);  // o_rdat is now valid in active region
        end
    endtask

    integer j;
    integer addr_base;

    initial begin : STIMULUS
        // Allow some initial settling
        repeat(2) @(posedge clk);

        // --- T1: Write 8 entries, read back ---
        $display("--- T1: Write 8 entries and read back ---");
        addr_base = 'h010;
        for (j = 0; j < 8; j = j + 1) begin
            drive_write(addr_base + j, 32'hA000_0000 | j, {B{1'b1}});
        end
        @(negedge clk);
        i_wena = 1'b0;
        for (j = 0; j < 8; j = j + 1) begin
            drive_read(addr_base + j);
            check_eq(1, o_rdat, 32'hA000_0000 | j);
        end

        // --- T2: Overwrite 3 entries ---
        $display("--- T2: Overwrite 3 entries ---");
        for (j = 0; j < 3; j = j + 1) begin
            drive_write(addr_base + j, 32'hB000_0000 | (j * 3), {B{1'b1}});
        end
        @(negedge clk);
        i_wena = 1'b0;
        for (j = 0; j < 3; j = j + 1) begin
            drive_read(addr_base + j);
            check_eq(2, o_rdat, 32'hB000_0000 | (j * 3));
        end

        // --- T3: Read-enable=0: output holds ---
        $display("--- T3: rena=0 holds output ---");
        @(negedge clk);
        i_radr = addr_base + 5;
        i_rena = 1'b0;
        @(posedge clk);
        @(posedge clk);
        check_eq(3, o_rdat, 32'hB000_0006);

        // --- T4: Single write-then-read ---
        $display("--- T4: Write address 0x100, read back ---");
        drive_write(10'h100, 32'hDEAD_BEEF, {B{1'b1}});
        @(negedge clk);
        i_wena = 1'b0;
        drive_read(10'h100);
        check_eq(4, o_rdat, 32'hDEAD_BEEF);

        // --- T5: SYNC_READ=0 — combinational read ---
        $display("--- T5: SYNC_READ=0 combinational read ---");
        @(negedge clk);
        i_wadr_c  = 10'h200;
        i_wdat_c  = 32'hBEEF_CAFE;
        i_wstrb_c = {B{1'b1}};
        i_wena_c  = 1'b1;
        i_radr_c  = 10'h200;
        @(posedge clk);
        @(negedge clk);
        i_wena_c = 1'b0;
        check_eq(5, o_rdat_c, 32'hBEEF_CAFE);

        // --- T6: SYNC_READ=0 — address switch is reflected immediately ---
        $display("--- T6: SYNC_READ=0 address switch ---");
        @(negedge clk);
        i_wadr_c  = 10'h201;
        i_wdat_c  = 32'hDEAD_C0DE;
        i_wstrb_c = {B{1'b1}};
        i_wena_c  = 1'b1;
        @(posedge clk);
        @(negedge clk);
        i_wena_c = 1'b0;
        i_radr_c = 10'h200;
        #1;
        check_eq(6, o_rdat_c, 32'hBEEF_CAFE);
        i_radr_c = 10'h201;
        #1;
        check_eq(6, o_rdat_c, 32'hDEAD_C0DE);

        // --- T7: Byte-enable write merges only the strobed lanes ---
        $display("--- T7: Byte-enable strobe write ---");
        // Pre-load address with a known value
        drive_write(10'h300, 32'hAABB_CCDD, {B{1'b1}});
        @(negedge clk);
        i_wena = 1'b0;
        drive_read(10'h300);
        check_eq(7, o_rdat, 32'hAABB_CCDD);
        // Update only byte 0 (LSB) and byte 2 — leave bytes 1 and 3 intact
        drive_write(10'h300, 32'h0011_2233, 4'b0101);
        @(negedge clk);
        i_wena = 1'b0;
        drive_read(10'h300);
        // bytes:    3      2      1      0
        // before: AA     BB     CC     DD
        // strobe   0      1      0      1
        // wdata   00     11     22     33
        // expect: AA     11     CC     33
        check_eq(7, o_rdat, 32'hAA11_CC33);

        // --- T8: RESET_RDAT=1 — i_rst_n=0 clears o_rdat ---
        $display("--- T8: RESET_RDAT clears o_rdat ---");
        // Load a value through the reset-capable DUT
        @(negedge clk);
        rst_n_r    = 1'b1;
        i_wadr_r  = 10'h050;
        i_wdat_r  = 32'hCAFE_F00D;
        i_wstrb_r = {B{1'b1}};
        i_wena_r  = 1'b1;
        @(posedge clk);
        @(negedge clk);
        i_wena_r = 1'b0;
        i_radr_r = 10'h050;
        i_rena_r = 1'b1;
        @(posedge clk);
        @(negedge clk);
        i_rena_r = 1'b0;
        @(posedge clk);
        check_eq(8, o_rdat_r, 32'hCAFE_F00D);   // pre-reset: loaded value
        // Pulse reset low for one cycle
        @(negedge clk);
        rst_n_r = 1'b0;
        @(posedge clk);
        @(negedge clk);
        rst_n_r = 1'b1;
        @(posedge clk);
        check_eq(8, o_rdat_r, 32'h0000_0000);   // post-reset: zero

        // --- T9: MEM_INIT_FILE preloads memory ---
        $display("--- T9: MEM_INIT_FILE preload ---");
        // The init file (simple_dual_port_memory_init.hex) preloads
        // addresses 0..3 with 0x11111111, 0x22222222, 0x33333333, 0x44444444.
        for (j = 0; j < 4; j = j + 1) begin
            @(negedge clk);
            i_radr_i = j[AW-1:0];
            i_rena_i = 1'b1;
            @(posedge clk);
            @(negedge clk);
            i_rena_i = 1'b0;
            @(posedge clk);
            check_eq(9, o_rdat_i, 32'h11111111 * (j + 1));
        end

        wait (env_done === 1'b1);
        pass_count = pass_count + env_pass;
        fail_count = fail_count + env_fail;
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : simple_dual_port_memory_tb
`default_nettype wire
