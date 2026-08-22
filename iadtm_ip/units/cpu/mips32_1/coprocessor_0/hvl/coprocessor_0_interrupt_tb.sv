`timescale 1ns / 1ps
`default_nettype none

module coprocessor_0_interrupt_tb;
    import coprocessor_0_hdl_pkg::*;

    localparam logic [7:0] CP0_STATUS_ADDR = {5'd12, 3'd0};
    localparam logic [31:0] IRQ0_ENABLE = (32'd1 << CP0_STATUS_IE_BIT)
                                           | (32'd1 << (CP0_STATUS_IM_LSB + 2));

    bit clk = 1'b0;
    bit rst_n = 1'b0;
    bit [1:0] cp0_en = '0;
    bit [1:0] cp0_we = '0;
    bit [7:0] cp0_addr [2] = '{default: '0};
    bit [31:0] cp0_wdata [2] = '{default: '0};
    bit [5:0] hw_irq = '0;
    bit [1:0] exception_req = '0;
    bit [1:0] eret_req = '0;

    wire [1:0] interrupt_pending;
    wire [31:0] exception_vector [2];
    wire [1:0] exception_taken;

    int pass_count = 0;
    int fail_count = 0;

    initial forever #5ns clk = ~clk;

    for (genvar core = 0; core < 2; core++) begin : gen_cp0
        coprocessor_0 #(
            .CORE_ID(core)
        ) u_dut (
            .i_clk(clk),
            .i_rst_n(rst_n),
            .cp0_en(cp0_en[core]),
            .cp0_we(cp0_we[core]),
            .cp0_addr(cp0_addr[core]),
            .cp0_wdata(cp0_wdata[core]),
            .cp0_rdata(),
            .cp0_ready(),
            .cp0_usable(),
            .cp0_tlbop(3'b000),
            .hw_irq(hw_irq),
            .interrupt_pending(interrupt_pending[core]),
            .exception_req(exception_req[core]),
            .exc_code(CP0_EXC_INT),
            .exc_epc(32'h8000_1000 + (core * 32'h100)),
            .exc_bd(1'b0),
            .exc_bad_vaddr_we(1'b0),
            .exc_bad_vaddr('0),
            .exc_tlb_refill(1'b0),
            .eret_req(eret_req[core]),
            .exception_vector(exception_vector[core]),
            .exception_taken(exception_taken[core]),
            .tlb_read_entry_hi('0),
            .tlb_read_entry_lo('0),
            .tlb_probe_hit(1'b0),
            .tlb_probe_index('0),
            .tlb_we(),
            .tlb_index(),
            .tlb_entry_hi(),
            .tlb_entry_lo(),
            .tlb_asid()
        );
    end

    task automatic check(input string label_text, input bit condition);
        if (condition) begin
            $display("[PASS] %s", label_text);
            pass_count++;
        end else begin
            $display("[FAIL] %s", label_text);
            fail_count++;
        end
    endtask

    task automatic write_status(input int core, input logic [31:0] value);
        @(negedge clk);
        cp0_en[core] = 1'b1;
        cp0_we[core] = 1'b1;
        cp0_addr[core] = CP0_STATUS_ADDR;
        cp0_wdata[core] = value;
        @(posedge clk);
        @(negedge clk);
        cp0_en[core] = 1'b0;
        cp0_we[core] = 1'b0;
    endtask

    initial begin
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        hw_irq[0] = 1'b1;
        #1ns;
        check("masked IRQ remains pending in neither core", interrupt_pending == 2'b00);

        write_status(0, IRQ0_ENABLE | (32'd1 << CP0_STATUS_BEV_BIT));
        #1ns;
        check("IRQ reaches enabled primary only", interrupt_pending == 2'b01);

        write_status(1, IRQ0_ENABLE | (32'd1 << CP0_STATUS_BEV_BIT));
        #1ns;
        check("broadcast IRQ reaches both enabled cores", interrupt_pending == 2'b11);

        @(negedge clk);
        exception_req = 2'b11;
        #1ns;
        check("both cores select boot general interrupt vector",
              exception_taken == 2'b11
              && exception_vector[0] == 32'hBFC0_0380
              && exception_vector[1] == 32'hBFC0_0380);
        @(posedge clk);
        @(negedge clk);
        exception_req = 2'b00;
        #1ns;
        check("EXL suppresses repeated level interrupt", interrupt_pending == 2'b00);

        eret_req = 2'b11;
        @(posedge clk);
        @(negedge clk);
        eret_req = 2'b00;
        #1ns;
        check("ERET unmasks still-asserted level interrupt", interrupt_pending == 2'b11);

        hw_irq[0] = 1'b0;
        #1ns;
        check("deasserted level clears both pending indications", interrupt_pending == 2'b00);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0)
            $display("[TEST] PASSED");
        else
            $fatal(1, "[TEST] FAILED");
        $finish;
    end
endmodule

`default_nettype wire
