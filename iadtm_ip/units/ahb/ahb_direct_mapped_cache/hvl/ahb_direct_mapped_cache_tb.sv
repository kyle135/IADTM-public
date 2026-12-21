// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps

module ahb_direct_mapped_cache_tb;
    localparam int A = 32;
    localparam int D = 32;

    logic clk = 1'b0;
    logic rst_n = 1'b0;

    logic s_hsel = 1'b0;
    logic [1:0] s_htrans = 2'b00;
    logic s_hwrite = 1'b0;
    logic [2:0] s_hsize = 3'b010;
    logic [A-1:0] s_haddr = '0;
    logic [D-1:0] s_hwdata = '0;
    logic [D-1:0] s_hrdata;
    logic s_hready;

    logic m_hsel;
    logic [1:0] m_htrans;
    logic m_hwrite;
    logic [2:0] m_hsize;
    logic [A-1:0] m_haddr;
    logic [D-1:0] m_hwdata;
    logic [D-1:0] m_hrdata;
    logic m_hready = 1'b1;

    localparam int MEM_DEPTH = 64;
    logic [D-1:0] mem_model [0:MEM_DEPTH-1];

    function automatic int mem_index(input logic [A-1:0] addr);
        mem_index = ((addr >> 2) % MEM_DEPTH);
    endfunction

    function automatic logic [D-1:0] mem_read_word(input logic [A-1:0] addr);
        mem_read_word = mem_model[mem_index(addr)];
    endfunction

    task automatic mem_write_word(input logic [A-1:0] addr, input logic [D-1:0] data);
        begin
            mem_model[mem_index(addr)] = data;
        end
    endtask

    always_ff @(posedge clk) begin
        if (m_hsel && m_hready && m_hwrite) begin
            mem_write_word(m_haddr, m_hwdata);
        end
    end

    // Transfers accepted by the memory
    int m_xfers = 0;
    always @(posedge clk) if (m_hsel && m_hready && m_htrans[1]) m_xfers++;

    assign m_hrdata = mem_read_word(m_haddr);

    always #5 clk = ~clk;

    ahb_direct_mapped_cache #( .A(A), .D(D) ) dut (
        .i_clk      (clk),
        .i_rst_n     (rst_n),
        .i_s_HSEL   (s_hsel),
        .i_s_HTRANS (s_htrans),
        .s_HWRITE   (s_hwrite),
        .s_HSIZE    (s_hsize),
        .s_HADDR    (s_haddr),
        .s_HWDATA   (s_hwdata),
        .s_HRDATA   (s_hrdata),
        .s_HREADY   (s_hready),
        .m_HSEL     (m_hsel),
        .m_HTRANS   (m_htrans),
        .m_HWRITE   (m_hwrite),
        .m_HSIZE    (m_hsize),
        .m_HADDR    (m_haddr),
        .m_HWDATA   (m_hwdata),
        .m_HRDATA   (m_hrdata),
        .m_HREADY   (m_hready)
    );

    task automatic drive_ahb_write(input logic [A-1:0] addr, input logic [D-1:0] data);
        begin
            s_hsel = 1'b1;
            s_htrans = 2'b10;
            s_hwrite = 1'b1;
            s_haddr = addr;
            s_hwdata = data;
            @(posedge clk);
            s_htrans = 2'b00;
            repeat (12) @(posedge clk);
        end
    endtask

    task automatic drive_ahb_read(input logic [A-1:0] addr);
        begin
            s_hsel = 1'b1;
            s_htrans = 2'b10;
            s_hwrite = 1'b0;
            s_haddr = addr;
            @(posedge clk);
            s_htrans = 2'b00;
            repeat (12) @(posedge clk);
        end
    endtask

    task automatic expect_read(input logic [D-1:0] expected, input logic [A-1:0] addr);
        begin
            drive_ahb_read(addr);
            if (s_hrdata !== expected) begin
                $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: expected %h, got %h", expected, s_hrdata);
                $fatal(1);
            end
        end
    endtask

    // A write into an idle bridge: HREADY is high in its address phase and stays high once
    // the transfer is done. The line fill before it is given time to end, and the signals
    // move after the edge, so the result doesn't depend on the simulator's event order.
    task automatic drive_ahb_write_and_wait_ready(input logic [A-1:0] addr, input logic [D-1:0] data);
        begin
            s_hsel = 1'b0; s_htrans = 2'b00;
            repeat (60) @(posedge clk);
            #1;
            if (s_hready !== 1'b1) begin
                $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: expected HREADY high while the bridge is idle");
                $fatal(1);
            end
            ahb_beat(addr, 3'b010, data);
            repeat (4) begin
                if (s_hready !== 1'b1) begin
                    $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: expected HREADY to remain high after the transfer completes");
                    $fatal(1);
                end
                @(posedge clk); #1;
            end
        end
    endtask

    task automatic expect_write_read(input logic [A-1:0] addr, input logic [D-1:0] data);
        begin
            drive_ahb_write(addr, data);
            expect_read(data, addr);
        end
    endtask

    task automatic drive_miss_with_delayed_memory(input logic [A-1:0] addr, input logic [D-1:0] data);
        begin
            s_hsel = 1'b1;
            s_htrans = 2'b10;
            s_hwrite = 1'b1;
            s_haddr = addr;
            s_hwdata = data;
            @(posedge clk);

            // Model a slower downstream memory response so the bridge must
            // hold the transfer pending until the memory subsystem is ready.
            m_hready = 1'b0;
            repeat (2) @(posedge clk);

            m_hready = 1'b1;
            s_htrans = 2'b00;
            repeat (6) @(posedge clk);
        end
    endtask

    task automatic drive_delayed_memory_follow_on_transfer(input logic [A-1:0] addr1, input logic [D-1:0] data1,
                                                           input logic [A-1:0] addr2, input logic [D-1:0] data2);
        begin
            drive_miss_with_delayed_memory(addr1, data1);
            drive_ahb_write(addr2, data2);
        end
    endtask

    task automatic drive_ahb_write_while_busy(input logic [A-1:0] addr1, input logic [D-1:0] data1,
                                              input logic [A-1:0] addr2, input logic [D-1:0] data2);
        begin
            s_hsel = 1'b1;
            s_htrans = 2'b10;
            s_hwrite = 1'b1;
            s_haddr = addr1;
            s_hwdata = data1;
            @(posedge clk);

            // Sample #1 after the edge, not at it: at the
            // edge itself the DUT's state flop may not have updated yet, and Questa and
            // that simulator order it differently (VER-061).
            repeat (2) begin
                #1;
                if (s_hready !== 1'b0) begin
                    $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: expected HREADY low while the first transfer is still pending");
                    $fatal(1);
                end
                @(posedge clk);
            end

            s_htrans = 2'b00;
            repeat (2) @(posedge clk);

            s_hsel = 1'b1;
            s_htrans = 2'b10;
            s_hwrite = 1'b1;
            s_haddr = addr2;
            s_hwdata = data2;
            @(posedge clk);
            s_htrans = 2'b00;
            repeat (8) @(posedge clk);
        end
    endtask

    task automatic drive_back_to_back_transactions(input logic [A-1:0] addr1, input logic [D-1:0] data1,
                                                  input logic [A-1:0] addr2, input logic [D-1:0] data2);
        begin
            s_hsel = 1'b1;
            s_htrans = 2'b10;
            s_hwrite = 1'b1;
            s_haddr = addr1;
            s_hwdata = data1;
            @(posedge clk);
            s_htrans = 2'b00;
            @(posedge clk);
            s_hsel = 1'b1;
            s_htrans = 2'b10;
            s_hwrite = 1'b1;
            s_haddr = addr2;
            s_hwdata = data2;
            @(posedge clk);
            s_htrans = 2'b00;
            repeat (8) @(posedge clk);
        end
    endtask

    // One transfer with AHB timing: the address for one phase, the data in the next
    task automatic ahb_beat(input logic [A-1:0] addr, input logic [2:0] size, input logic [D-1:0] data);
        @(posedge clk); #1;
        s_hsel = 1'b1; s_htrans = 2'b10; s_hwrite = 1'b1; s_hsize = size; s_haddr = addr;
        @(posedge clk); #1;
        s_hsel = 1'b0; s_htrans = 2'b00; s_hwrite = 1'b0; s_hwdata = data;
        while (!s_hready) begin @(posedge clk); #1; end
        @(posedge clk); #1;
        s_hsize = 3'b010;
    endtask

    task automatic expect_beat(input logic [A-1:0] addr, input logic [D-1:0] expected);
        @(posedge clk); #1;
        s_hsel = 1'b1; s_htrans = 2'b10; s_hwrite = 1'b0; s_hsize = 3'b010; s_haddr = addr;
        @(posedge clk); #1;
        s_hsel = 1'b0; s_htrans = 2'b00;
        while (!s_hready) begin @(posedge clk); #1; end
        if (s_hrdata !== expected) begin
            $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: 0x%h reads %h, expected %h", addr, s_hrdata, expected);
            $fatal(1);
        end
        @(posedge clk); #1;
    endtask

    initial begin
        integer i;
        for (i = 0; i < MEM_DEPTH; i = i + 1) begin
            mem_model[i] = 32'hfeed_f00d;
        end

        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;

        // Write a word into the cache and read it back.
        expect_write_read(32'h0000_0000, 32'hdead_beef);

        // Write a second word in the same cache line and read it back.
        expect_write_read(32'h0000_0004, 32'h1234_5678);

        // Write and read a second cache entry on a different line to confirm
        // the wrapper handles distinct cache entries independently.
        expect_write_read(32'h0000_0010, 32'hc0de_f00d);

        // Exercise a fresh miss path with a new address and confirm the
        // wrapper returns the newly loaded value from memory.
        drive_ahb_write(32'h0000_0040, 32'h0bad_c0de);
        expect_read(32'hfeed_f00d, 32'h0000_0040);

        // Timing regression: verify the slave bridge remains ready after a
        // completed transfer and can accept a follow-on transaction.
        drive_ahb_write_and_wait_ready(32'h0000_0044, 32'h1122_3344);
        expect_beat(32'h0000_0044, 32'h1122_3344);

        // Slow-memory timing regression: the miss-fill path should complete
        // cleanly even when the downstream memory response is delayed.
        drive_miss_with_delayed_memory(32'h0000_00a0, 32'habcd_1234);
        expect_read(32'habcd_1234, 32'h0000_00a0);

        // Follow-on transfer regression: after a delayed-memory miss fills
        // the cache, the wrapper should accept another transaction without
        // getting stuck in the previous transfer cycle.
        drive_delayed_memory_follow_on_transfer(32'h0000_00a4, 32'hdead_0001,
                                                32'h0000_00a8, 32'hbeef_0002);
        expect_read(32'hbeef_0002, 32'h0000_00a8);

        // Complex dirty-line eviction: a conflicting line should write back the
        // prior dirty line to memory before the new line is filled and read back.
        drive_ahb_write(32'h0000_0080, 32'h5566_7788);
        repeat (60) @(posedge clk);
        if (mem_read_word(32'h0000_0040) !== 32'h0bad_c0de) begin
            $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: expected dirty writeback to memory at 0x40");
            $fatal(1);
        end
        expect_read(32'h5566_7788, 32'h0000_0080);

        // Repeated miss/writeback sequence: after one dirty line has been
        // written back, hit a new conflicting line twice so the controller must
        // revisit the miss/fill path and retain the correct downstream state.
        drive_ahb_write(32'h0000_00c0, 32'h1111_2222);
        repeat (60) @(posedge clk);
        drive_ahb_write(32'h0000_00c4, 32'h3333_4444);
        repeat (60) @(posedge clk);
        expect_read(32'h3333_4444, 32'h0000_00c4);

        // Back-to-back AHB transactions: the wrapper should accept the second
        // request without getting stuck after the first one is issued.
        drive_back_to_back_transactions(32'h0000_0050, 32'h0bad_c0de,
                                         32'h0000_0054, 32'h5566_7788);

        // Reset/restart regression: after a burst of prior traffic, assert reset,
        // release it, and verify the wrapper can accept a fresh transaction.
        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);
        expect_write_read(32'h0000_0060, 32'h1234_5678);

        // Complex scenario: keep the bus busy through an initial transfer and
        // then exercise a follow-on transaction once the first one has completed.
        drive_ahb_write_while_busy(32'h0000_0058, 32'h9999_aaaa,
                                    32'h0000_005c, 32'hbbbb_cccc);

        // Byte and halfword writes change only their own bytes, on a hit and on a miss
        // (0x64-0x6C is in no line yet, or in one that holds the marker from memory).
        s_hsize = 3'b010;
        repeat (20) @(posedge clk);
        ahb_beat(32'h0000_0068, 3'b010, 32'h1122_3344);
        ahb_beat(32'h0000_0069, 3'b000, 32'h0000_AA00);
        ahb_beat(32'h0000_006a, 3'b001, 32'h5566_0000);
        expect_beat(32'h0000_0068, 32'h5566_AA44);
        for (i = 0; i < 4; i = i + 1) mem_write_word(32'h0000_00d0 + 4 * i, 32'hA0A1_A2A0 + i);
        for (i = 0; i < 4; i = i + 1) begin
            ahb_beat(32'h0000_0010, 3'b010, 32'h0);     // the same line index: evict
            ahb_beat(32'h0000_00d1 + 4 * i, 3'b000, 32'h0000_7700);
            expect_beat(32'h0000_00d0 + 4 * i, 32'hA0A1_77A0 + i);
        end

        // A read whose address phase ends in the cycle the transfer before it completes,
        // as another master's does behind ahb_arbiter
        ahb_beat(32'h0000_0068, 3'b010, 32'h0000_1111);
        ahb_beat(32'h0000_006c, 3'b010, 32'h0000_2222);
        s_hsel = 1'b1; s_htrans = 2'b10; s_hwrite = 1'b0; s_hsize = 3'b010; s_haddr = 32'h0000_0068;
        @(posedge clk); #1;
        s_haddr = 32'h0000_006c;
        while (!s_hready) begin @(posedge clk); #1; end
        if (s_hrdata !== 32'h0000_1111) begin
            $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: first pipelined read %h", s_hrdata);
            $fatal(1);
        end
        @(posedge clk); #1;
        s_hsel = 1'b0; s_htrans = 2'b00;
        while (!s_hready) begin @(posedge clk); #1; end
        if (s_hrdata !== 32'h0000_2222) begin
            $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: second pipelined read %h", s_hrdata);
            $fatal(1);
        end

        // A miss on a clean line reads its four words and nothing more. An extra read's late
        // answer would be taken for the first word of the next miss.
        expect_beat(32'h0000_0010, mem_read_word(32'h0000_0010));
        repeat (20) @(posedge clk);
        m_xfers = 0;
        expect_beat(32'h0000_00d0, mem_read_word(32'h0000_00d0));
        repeat (20) @(posedge clk);
        if (m_xfers != 4) begin
            $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: a line fill made %0d transfers, expected 4", m_xfers);
            $fatal(1);
        end

        $display("[ahb_direct_mapped_cache_tb] SIMULATION PASS");
        $finish;
    end
endmodule
