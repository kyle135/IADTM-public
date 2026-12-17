// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for sms_cpu_map.
//  Drives synthetic Z80 bus cycles and verifies:
//    - cart ROM bring-up stub read (JP $0000 -> C3 00 00 at address 0)
//    - WRAM readback and the C000/E000 mirror (addr[12:0] aliasing)
//    - mapper control registers FFFC-FFFF write/readback
//    - I/O read decode (VDP $BE/$BF, joypads $DC/$DD, unmapped = $FF)
//    - I/O write-pulse decode (VDP $BE/$BF, PSG $7F)
//    - VDP -> CPU interrupt passthrough
//  Failures accumulate in 'failures'; a nonzero count $fatal()s at the end.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module sms_cpu_map_tb;

    //-----------------------------------------------------------------------------------
    // Local signals
    //-----------------------------------------------------------------------------------
    // Global signals                           //---------------------------------------
    logic        clk;                           // System clock
    logic        rst_n;                          // Active-low asynchronous reset
    // CPU memory and I/O bus                   //---------------------------------------
    logic [15:0] cpu_addr;                      // CPU address bus
    logic [ 7:0] cpu_wdata;                     // CPU write data bus
    logic        cpu_mreq_n;                    // Memory request (active-low)
    logic        cpu_iorq_n;                    // I/O request (active-low)
    logic        cpu_rd_n;                      // Read strobe (active-low)
    logic        cpu_wr_n;                      // Write strobe (active-low)
    logic [7:0]  cpu_rdata;                     // CPU read data bus
    // Joypad and VDP sideband                  //---------------------------------------
    logic [7:0]  joypad1_state;                 // Joypad 1 sampled state
    logic [7:0]  joypad2_state;                 // Joypad 2 sampled state
    // VDP read data and interrupt inputs       //---------------------------------------
    logic [7:0]  vdp_data_rdata;                // VDP data read bus
    logic [7:0]  vdp_ctrl_rdata;                // VDP control read bus
    logic        vdp_int_n;                     // VDP interrupt (active-low)
    // VDP/PSG outgoing control                 //---------------------------------------
    logic        vdp_data_wr;                   // VDP data port write pulse
    logic        vdp_ctrl_wr;                   // VDP control port write pulse
    logic [7:0]  vdp_wdata;                     // VDP write data
    // PSG control                              //---------------------------------------
    logic        psg_wr;                        // PSG write pulse
    logic [7:0]  psg_wdata;                     // PSG write data
    // CPU interrupt output                     //---------------------------------------
    logic        cpu_int_n;                     // CPU interrupt (active-low)

    int failures;                               // Count of failed checks




    always #5 clk = ~clk;

    // Deassert all Z80 bus strobes (bus idle).
    task automatic idle_bus;
        begin
            cpu_mreq_n = 1'b1;
            cpu_iorq_n = 1'b1;
            cpu_rd_n   = 1'b1;
            cpu_wr_n   = 1'b1;
        end
    endtask

    // Z80 memory write: drive addr/data + MREQ + WR at negedge, clock one posedge to
    // commit the registered write, then return the bus to idle.
    task automatic mem_write(input [15:0] adr, input [7:0] dat);
        begin
            @(negedge clk);
            cpu_addr   = adr;
            cpu_wdata  = dat;
            cpu_mreq_n = 1'b0;
            cpu_iorq_n = 1'b1;
            cpu_rd_n   = 1'b1;
            cpu_wr_n   = 1'b0;
            @(posedge clk);
            @(negedge clk);
            idle_bus();
        end
    endtask

    // Z80 memory read: drive addr + MREQ + RD, sample the combinational o_cpu_rdata
    // after #1, and compare to exp (WRAM rdata was registered by the prior idle posedge).
    task automatic mem_read_check(input [15:0] adr, input [7:0] exp, input [255:0] name);
        begin
            @(negedge clk);
            cpu_addr   = adr;
            cpu_mreq_n = 1'b0;
            cpu_iorq_n = 1'b1;
            cpu_rd_n   = 1'b0;
            cpu_wr_n   = 1'b1;
            #1;
            if (cpu_rdata !== exp) begin
                failures = failures + 1;
                $display("FAIL %-28s adr=%h exp=%h got=%h", name, adr, exp, cpu_rdata);
            end else begin
                $display("PASS %-28s adr=%h got=%h", name, adr, cpu_rdata);
            end
            @(negedge clk);
            idle_bus();
        end
    endtask

    // Z80 I/O read on port {00,port}: drive IORQ + RD and sample the combinational read
    // data (VDP data/ctrl, joypads, or $FF for an unmapped port).
    task automatic io_read_check(input [7:0] port, input [7:0] exp, input [255:0] name);
        begin
            @(negedge clk);
            cpu_addr   = {8'h00, port};
            cpu_mreq_n = 1'b1;
            cpu_iorq_n = 1'b0;
            cpu_rd_n   = 1'b0;
            cpu_wr_n   = 1'b1;
            #1;
            if (cpu_rdata !== exp) begin
                failures = failures + 1;
                $display("FAIL %-28s port=%h exp=%h got=%h", name, port, exp, cpu_rdata);
            end else begin
                $display("PASS %-28s port=%h got=%h", name, port, cpu_rdata);
            end
            @(negedge clk);
            idle_bus();
        end
    endtask

    // Z80 I/O write on port {00,port}: predict which write pulse should fire from the
    // port number and check the DUT's decode.
    task automatic io_write_check(input [7:0] port, input [7:0] dat, input [255:0] name);
        logic exp_vdp_data_wr;
        logic exp_vdp_ctrl_wr;
        logic exp_psg_wr;
        logic data_ok;
        begin
            exp_vdp_data_wr = (port == 8'hBE);
            exp_vdp_ctrl_wr = (port == 8'hBF);
            exp_psg_wr      = (port == 8'h7F);

            @(negedge clk);
            cpu_addr   = {8'h00, port};
            cpu_wdata  = dat;
            cpu_mreq_n = 1'b1;
            cpu_iorq_n = 1'b0;
            cpu_rd_n   = 1'b1;
            cpu_wr_n   = 1'b0;
            // The DUT's write pulses are registered, so clock the posedge where the
            // one-cycle pulse fires, then sample. Only the targeted peripheral latches
            // the write data, so check that peripheral's data only.
            @(posedge clk);
            #1;
            data_ok = exp_vdp_data_wr ? (vdp_wdata === dat) :
                      exp_vdp_ctrl_wr ? (vdp_wdata === dat) :
                      exp_psg_wr      ? (psg_wdata === dat) : 1'b1;
            if ((vdp_data_wr !== exp_vdp_data_wr) ||
                (vdp_ctrl_wr !== exp_vdp_ctrl_wr) ||
                (psg_wr !== exp_psg_wr) ||
                !data_ok) begin
                failures = failures + 1;
                $display("FAIL %-28s port=%h dat=%h", name, port, dat);
            end else begin
                $display("PASS %-28s port=%h dat=%h", name, port, dat);
            end
            @(negedge clk);
            idle_bus();
        end
    endtask

    initial begin
        clk           = 1'b0;
        rst_n          = 1'b0;
        cpu_addr      = 16'h0000;
        cpu_wdata     = 8'h00;
        // Sideband inputs the checks below expect to read back: joypad1=A5, joypad2=5A,
        // vdp_data=12, vdp_ctrl=34 (returned at $DC/$DD/$BE/$BF respectively).
        joypad1_state = 8'hA5;
        joypad2_state = 8'h5A;
        vdp_data_rdata = 8'h12;
        vdp_ctrl_rdata = 8'h34;
        vdp_int_n      = 1'b1;
        failures       = 0;

        idle_bus();

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // ROM stub read checks.
        mem_read_check(16'h0000, 8'hC3, "rom_stub_0000");
        mem_read_check(16'h0001, 8'h00, "rom_stub_0001");

        // WRAM and mirror checks.
        mem_write(16'hC000, 8'h8A);
        mem_read_check(16'hC000, 8'h8A, "wram_base_readback");
        mem_read_check(16'hE000, 8'h8A, "wram_mirror_read");

        mem_write(16'hE123, 8'h55);
        mem_read_check(16'hC123, 8'h55, "wram_mirror_writeback");

        // Mapper register write/read checks.
        mem_write(16'hFFFC, 8'h10);
        mem_write(16'hFFFD, 8'h21);
        mem_write(16'hFFFE, 8'h32);
        mem_write(16'hFFFF, 8'h43);
        mem_read_check(16'hFFFC, 8'h10, "mapper_ram_ctrl");
        mem_read_check(16'hFFFD, 8'h21, "mapper_slot0");
        mem_read_check(16'hFFFE, 8'h32, "mapper_slot1");
        mem_read_check(16'hFFFF, 8'h43, "mapper_slot2");

        // I/O read checks.
        io_read_check(8'hBE, 8'h12, "io_vdp_data_read");
        io_read_check(8'hBF, 8'h34, "io_vdp_ctrl_read");
        io_read_check(8'hDC, 8'hA5, "io_joypad1_read");
        io_read_check(8'hDD, 8'h5A, "io_joypad2_read");
        io_read_check(8'h00, 8'hFF, "io_unmapped_default");

        // I/O write decode checks.
        io_write_check(8'hBE, 8'h99, "io_vdp_data_write");
        io_write_check(8'hBF, 8'h77, "io_vdp_ctrl_write");
        io_write_check(8'h7F, 8'h66, "io_psg_write");

        // Interrupt passthrough check.
        // Interrupt passthrough: o_cpu_int_n just follows i_vdp_int_n; drive it both ways
        // and confirm the CPU INT line tracks it.
        vdp_int_n = 1'b0;
        #1;
        if (cpu_int_n !== 1'b0) begin
            failures = failures + 1;
            $display("FAIL irq_passthrough_low");
        end else begin
            $display("PASS irq_passthrough_low");
        end

        vdp_int_n = 1'b1;
        #1;
        if (cpu_int_n !== 1'b1) begin
            failures = failures + 1;
            $display("FAIL irq_passthrough_high");
        end else begin
            $display("PASS irq_passthrough_high");
        end

        if (failures == 0) begin
            $display("PASS: sms_cpu_map_tb completed with zero failures.");
        end else begin
            $display("FAIL: sms_cpu_map_tb completed with %0d failure(s).", failures);
            $fatal(1);
        end

        $finish;
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    sms_cpu_map dut
    (
        .i_clk           (clk),
        .i_rst_n          (rst_n),
        .i_cpu_addr      (cpu_addr),
        .i_cpu_wdata     (cpu_wdata),
        .i_cpu_mreq_n    (cpu_mreq_n),
        .i_cpu_iorq_n    (cpu_iorq_n),
        .i_cpu_rd_n      (cpu_rd_n),
        .i_cpu_wr_n      (cpu_wr_n),
        .o_cpu_rdata     (cpu_rdata),
        .i_joypad1_state (joypad1_state),
        .i_joypad2_state (joypad2_state),
        .i_vdp_data_rdata(vdp_data_rdata),
        .i_vdp_ctrl_rdata(vdp_ctrl_rdata),
        .i_vdp_int_n     (vdp_int_n),
        .o_vdp_data_wr   (vdp_data_wr),
        .o_vdp_ctrl_wr   (vdp_ctrl_wr),
        .o_vdp_wdata     (vdp_wdata),
        .o_psg_wr        (psg_wr),
        .o_psg_wdata     (psg_wdata),
        .o_cpu_int_n     (cpu_int_n));

endmodule
`default_nettype wire
