// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// data_memory_posted_tb - random loads and stores against a pipelined AHB memory
//
// The driver is the execute stage: it holds an access while memory_stall is high and may
// present the next one in the following cycle. The memory takes an address phase with
// every HREADY, so also during a data phase, and adds random wait states. Checked:
//   * the transfers appear on the bus in program order, each with its address, size, lanes
//     and data, and an address phase does not change while it waits;
//   * loads return what the stores before them wrote;
//   * at the end o_store_pending falls and every store has been reported done;
//   * without POSTED_STORES = 2 no address phase overlaps a data phase; with it some do.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module data_memory_posted_tb #(parameter int POSTED_STORES = 0);
    import mips32_1_hdl_pkg::*;
    localparam int OPS = 40000;

    logic        clk = 1'b0, rst_n = 1'b0;
    logic        rd = 1'b0, wr = 1'b0;
    logic [5:0]  op = SW_OP;
    logic [31:0] adr = '0, wdat = '0, rdat;
    logic        stall, align_fault, sc_fail, pending, done;
    logic [31:0] done_adr;
    logic        hsel, hwrite, hready;
    logic [1:0]  htrans;
    logic [2:0]  hsize;
    logic [3:0]  hprot, hwstrb;
    logic [31:0] haddr, hwdata, hrdata;
    always #5 clk = ~clk;

    data_memory #(.WRITE_STROBES(1'b1), .POSTED_STORES(POSTED_STORES)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .memory_op_code(op), .memory_op_class(3'b000), .memory_address(adr), .memory_cacheable(1'b1),
        .memory_write_data(wdat), .memory_reg_data(32'd0),
        .memory_read(rd), .memory_write(wr), .memory_read_data(rdat),
        .memory_stall(stall), .memory_align_fault(align_fault), .memory_sc_fail(sc_fail),
        .o_store_pending(pending), .o_store_done(done), .o_store_addr(done_adr),
        .HSEL(hsel), .HWRITE(hwrite), .HTRANS(htrans), .HSIZE(hsize), .HPROT(hprot),
        .HADDR(haddr), .HWDATA(hwdata), .HWSTRB(hwstrb), .HRDATA(hrdata), .HREADY(hready), .HRESP(1'b0)
    );

    // Program order: what the bus must show
    typedef struct packed {logic we; logic [2:0] size; logic [31:0] adr; logic [3:0] be; logic [31:0] dat;} xfer_t;
    xfer_t       want [$];
    logic [7:0]  model [0:255];        // memory as the program sees it
    logic [7:0]  mem   [0:255];        // memory behind the bus
    int          overlaps = 0, stores = 0, dones = 0, wait_max = 0;

    // Pipelined memory
    logic        dp_r = 1'b0;          // a data phase is in progress
    xfer_t       cur_r;
    int          waits_r = 0;
    logic        ap_wait_r = 1'b0;     // an address phase was refused
    logic [35:0] ap_r;
    assign hready = (waits_r == 0);
    assign hrdata = (dp_r && hready && !cur_r.we)
                    ? {mem[{cur_r.adr[7:2], 2'd3}], mem[{cur_r.adr[7:2], 2'd2}],
                       mem[{cur_r.adr[7:2], 2'd1}], mem[{cur_r.adr[7:2], 2'd0}]} : 32'hDEAD_DEAD;

    always @(posedge clk) if (rst_n) begin
        automatic logic ap = hsel && htrans[1];
        if (waits_r != 0) waits_r <= waits_r - 1;
        if (ap_wait_r && (!ap || ({hwrite, hsize, haddr} !== ap_r)))
            $fatal(1, "an address phase changed while it waited");
        ap_wait_r <= ap && !hready;
        ap_r      <= {hwrite, hsize, haddr};
        if (dp_r && cur_r.we && ((hwstrb !== cur_r.be) || (((hwdata ^ cur_r.dat) &
                {{8{cur_r.be[3]}}, {8{cur_r.be[2]}}, {8{cur_r.be[1]}}, {8{cur_r.be[0]}}}) != 0)))
            $fatal(1, "store to %08x: data %08x/%b expected %08x/%b", cur_r.adr, hwdata, hwstrb,
                   cur_r.dat, cur_r.be);
        if (hready) begin
            if (dp_r && cur_r.we)
                for (int b = 0; b < 4; b++)
                    if (cur_r.be[b]) mem[{cur_r.adr[7:2], 2'(b)}] <= hwdata[8*b +: 8];
            dp_r <= ap;
            if (ap) begin
                if (dp_r) overlaps++;
                if (want.size() == 0) $fatal(1, "a transfer nobody asked for, at %08x", haddr);
                cur_r <= want[0];
                if ({hwrite, hsize, haddr} !== {want[0].we, want[0].size, want[0].adr})
                    $fatal(1, "bus shows we=%b size=%0d %08x, program order wants we=%b size=%0d %08x",
                           hwrite, hsize, haddr, want[0].we, want[0].size, want[0].adr);
                void'(want.pop_front());
                waits_r <= $urandom_range(wait_max);
            end
        end
        if (done) dones++;
    end

    task automatic issue(input logic we, input int size, input logic [7:0] a, input logic [31:0] d);
        xfer_t x;
        logic [31:0] expect_rd;
        x.we   = we;
        x.size = 3'(size);
        x.adr  = {24'h000012, a};
        x.be   = (size == 0) ? 4'b0001 << a[1:0] : (size == 1) ? 4'b0011 << a[1:0] : 4'b1111;
        x.dat  = d << (8 * a[1:0]);
        want.push_back(x);
        for (int b = 0; b < (1 << size); b++)
            if (we) model[a + 8'(b)] = d[8*b +: 8];
        expect_rd = 32'd0;
        for (int b = 0; b < (1 << size); b++) expect_rd[8*b +: 8] = model[a + 8'(b)];
        rd = !we; wr = we; adr = x.adr; wdat = d;
        op = we ? ((size == 0) ? SB_OP : (size == 1) ? SH_OP : SW_OP)
                : ((size == 0) ? LBU_OP : (size == 1) ? LHU_OP : LW_OP);
        #1;
        while (stall) begin @(posedge clk); #1; end
        if (!we && (rdat !== expect_rd))
            $fatal(1, "load of %08x: %08x expected %08x", x.adr, rdat, expect_rd);
        if (we && (POSTED_STORES != 0)) stores++;
        @(posedge clk); #1;
        rd = 1'b0; wr = 1'b0; adr = $urandom; wdat = $urandom;
    endtask

    initial begin
        for (int i = 0; i < 256; i++) begin mem[i] = 8'($urandom); model[i] = mem[i]; end
        repeat (3) @(posedge clk);
        #1 rst_n = 1'b1;
        for (int n = 0; n < OPS; n++) begin
            automatic int size = $urandom_range(2);
            if (n % 1000 == 0) wait_max = (n / 1000) % 5;
            // few addresses, so loads often meet a store that is still in the buffer
            issue($urandom_range(99) < 60, size, 8'(($urandom_range(31) >> size) << size), $urandom);
            if ($urandom_range(3) == 0) repeat ($urandom_range(6)) @(posedge clk);
            #1;
        end
        repeat (60) @(posedge clk);
        if ((want.size() != 0) || pending || (dones != stores))
            $fatal(1, "at the end: %0d transfers missing, pending=%b, %0d of %0d stores done",
                   want.size(), pending, dones, stores);
        if ((POSTED_STORES == 2) != (overlaps != 0))
            $fatal(1, "%0d overlapped address phases with POSTED_STORES = %0d", overlaps, POSTED_STORES);
        for (int i = 0; i < 256; i++)
            if (mem[i] !== model[i]) $fatal(1, "memory byte %02x differs", i);
        $display("[data_memory_posted_tb] RESULT: PASS POSTED_STORES=%0d ops=%0d overlaps=%0d clocks=%0d",
                 POSTED_STORES, OPS, overlaps, $time / 10);
        $finish;
    end
    initial begin #50_000_000; $fatal(1, "timeout"); end
endmodule
