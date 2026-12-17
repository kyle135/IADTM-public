// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps

module apb_ps2_controller_tb;
    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 1;

    localparam logic [A-1:0] ADDR_DATA    = 'h00;
    localparam logic [A-1:0] ADDR_STATUS  = 'h04;
    localparam logic [A-1:0] ADDR_CONTROL = 'h08;

    logic pclk;
    logic presetn;

    logic [A-1:0] paddr;
    logic [2:0]   pprot;
    logic [O-1:0] pselx;
    logic         penable;
    logic         pwrite;
    logic [D-1:0] pwdata;
    logic [(D/8)-1:0] pstrb;
    logic         pready;
    logic [D-1:0] prdata;
    logic         pslverr;

    logic ps2_clk_i;
    logic ps2_data_i;
    logic irq_o;

    int pass_count = 0;
    int fail_count = 0;

    apb_ps2_controller #(
        .D(D),
        .A(A),
        .O(O),
        .I(0)
    ) u_dut (
        .i_pclk    (pclk),
        .i_presetn (presetn),
        .i_paddr   (paddr),
        .i_pprot   (pprot),
        .i_pselx   (pselx),
        .i_penable (penable),
        .i_pwrite  (pwrite),
        .i_pwdata  (pwdata),
        .i_pstrb   (pstrb),
        .o_pready  (pready),
        .o_prdata  (prdata),
        .o_pslverr (pslverr),
        .i_ps2_clk (ps2_clk_i),
        .i_ps2_data(ps2_data_i),
        .o_irq     (irq_o)
    );

    initial pclk = 1'b0;
    always #5ns pclk = ~pclk;

    task automatic check_equal(
        input string lbl,
        input logic [31:0] exp,
        input logic [31:0] got
    );
        if (exp !== got) begin
            $display("[FAIL] %s expected=0x%08h got=0x%08h", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s value=0x%08h", lbl, got);
            pass_count++;
        end
    endtask

    task automatic check_bit(
        input string lbl,
        input logic exp,
        input logic got
    );
        if (exp !== got) begin
            $display("[FAIL] %s expected=%0b got=%0b", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s value=%0b", lbl, got);
            pass_count++;
        end
    endtask

    task automatic apb_idle;
        begin
            paddr   = '0;
            pprot   = '0;
            pselx   = '0;
            penable = 1'b0;
            pwrite  = 1'b0;
            pwdata  = '0;
            pstrb   = {(D/8){1'b1}};
        end
    endtask

    task automatic apb_write(input logic [A-1:0] addr, input logic [D-1:0] data);
        begin
            @(negedge pclk);
            paddr   = addr;
            pselx   = 'b1;
            pwrite  = 1'b1;
            penable = 1'b0;
            pwdata  = data;
            pstrb   = {(D/8){1'b1}};

            @(posedge pclk);
            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            @(negedge pclk);
            apb_idle();
        end
    endtask

    task automatic apb_read(input logic [A-1:0] addr, output logic [D-1:0] data);
        begin
            @(negedge pclk);
            paddr   = addr;
            pselx   = 'b1;
            pwrite  = 1'b0;
            penable = 1'b0;
            pwdata  = '0;
            pstrb   = {(D/8){1'b1}};

            @(posedge pclk);
            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            data = prdata;

            @(negedge pclk);
            apb_idle();
        end
    endtask

    task automatic ps2_send_bit(input logic b);
        begin
            ps2_data_i = b;
            #60ns;
            ps2_clk_i  = 1'b0;
            #60ns;
            ps2_clk_i  = 1'b1;
            #60ns;
        end
    endtask

    task automatic ps2_send_byte(
        input logic [7:0] data,
        input logic       force_bad_parity,
        input logic       force_bad_stop
    );
        logic parity;
        int i;
        begin
            parity = ~(^data); // odd parity bit
            if (force_bad_parity)
                parity = ~parity;

            // Start
            ps2_send_bit(1'b0);

            // Data bits (LSB first)
            for (i = 0; i < 8; i++)
                ps2_send_bit(data[i]);

            // Parity + Stop
            ps2_send_bit(parity);
            ps2_send_bit(force_bad_stop ? 1'b0 : 1'b1);

            // Idle bus
            ps2_data_i = 1'b1;
            #100ns;
        end
    endtask

    initial begin
        logic [31:0] rd;

        $dumpfile("apb_ps2_controller.vcd");
        $dumpvars(0, apb_ps2_controller_tb);

        apb_idle();
        ps2_clk_i  = 1'b1;
        ps2_data_i = 1'b1;
        presetn    = 1'b0;

        repeat (4) @(posedge pclk);
        presetn = 1'b1;
        repeat (2) @(posedge pclk);

        // Enable interrupt generation.
        apb_write(ADDR_CONTROL, 32'h0000_0001);

        // Valid byte receive path.
        ps2_send_byte(8'h5A, 1'b0, 1'b0);
        repeat (2) @(posedge pclk);

        apb_read(ADDR_STATUS, rd);
        check_bit("status.rx_valid after valid frame", 1'b1, rd[0]);
        check_bit("status.parity_error clear", 1'b0, rd[1]);
        check_bit("status.framing_error clear", 1'b0, rd[2]);
        check_bit("irq asserted", 1'b1, irq_o);

        apb_read(ADDR_DATA, rd);
        check_equal("data pop", 32'h0000_005A, rd);
        check_bit("irq clears after data read", 1'b0, irq_o);

        apb_read(ADDR_STATUS, rd);
        check_bit("status.rx_valid cleared", 1'b0, rd[0]);

        // Parity error path.
        ps2_send_byte(8'h33, 1'b1, 1'b0);
        repeat (2) @(posedge pclk);
        apb_read(ADDR_STATUS, rd);
        check_bit("status.parity_error set", 1'b1, rd[1]);

        // Clear errors via control[1]. Keep IRQ enable high.
        apb_write(ADDR_CONTROL, 32'h0000_0003);
        apb_read(ADDR_STATUS, rd);
        check_bit("status.parity_error cleared", 1'b0, rd[1]);
        check_bit("status.framing_error cleared", 1'b0, rd[2]);

        // Overflow path: receive two bytes without popping first data.
        ps2_send_byte(8'hA1, 1'b0, 1'b0);
        ps2_send_byte(8'hB2, 1'b0, 1'b0);
        repeat (2) @(posedge pclk);
        apb_read(ADDR_STATUS, rd);
        check_bit("status.overflow set", 1'b1, rd[3]);

        // Read first byte should still be retained.
        apb_read(ADDR_DATA, rd);
        check_equal("overflow retains first byte", 32'h0000_00A1, rd);

        // Invalid address should raise PSLVERR during access.
        @(posedge pclk);
        paddr   <= 'h7C;
        pselx   <= 'b1;
        pwrite  <= 1'b0;
        penable <= 1'b0;
        @(posedge pclk);
        penable <= 1'b1;
        @(posedge pclk);
        check_bit("invalid addr pslverr", 1'b1, pslverr);
        apb_idle();

        $display("[SUMMARY] apb_ps2_controller_tb: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count > 0)
            $finish(1);
        else
            $finish(0);
    end

endmodule : apb_ps2_controller_tb

`default_nettype wire
