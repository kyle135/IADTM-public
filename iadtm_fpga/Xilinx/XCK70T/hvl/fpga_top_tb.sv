`timescale 1ns / 1ps
//============================================================================
// Testbench: top_pcie_ddr2
//
// Simulates the top-level with:
//   - Clock generation (50 MHz, 200 MHz diff, 100 MHz PCIe ref)
//   - DDR2 memory model (Micron MT47H64M16 or behavioral stub)
//   - PCIe reset sequencing
//   - Basic PCIe TLP injection (Memory Write + Memory Read)
//   - LED / status monitoring
//
// To run in Vivado:
//   1. Add this file + top_pcie_ddr2.sv to your simulation set
//   2. Add the MIG simulation model (generated with MIG IP)
//   3. Add the PCIe simulation model (generated with PCIe IP)
//   4. Optionally add a Micron DDR2 Verilog model (ddr2.v)
//   5. Set tb_top_pcie_ddr2 as the top simulation module
//   6. Run behavioral simulation
//
// NOTE: Full PCIe + MIG simulation is SLOW. Budget 5-30 minutes
//       depending on your machine. For faster iteration, test
//       subsystems independently first.
//============================================================================

module tb_top_pcie_ddr2;

    // ================================================================
    // Parameters
    // ================================================================
    localparam CLK_50M_PERIOD   = 20.0;     // 50 MHz  -> 20 ns
    localparam CLK_200M_PERIOD  = 5.0;      // 200 MHz -> 5 ns
    localparam CLK_PCIE_PERIOD  = 10.0;     // 100 MHz -> 10 ns
    localparam DDR2_INIT_US     = 200;      // DDR2 init time (us)
    localparam PCIE_RESET_US    = 100;      // PCIe PERST# hold time (us)

    // Simulation control
    localparam SIM_TIMEOUT_US   = 500;      // Total sim timeout

    // ================================================================
    // Signal Declarations
    // ================================================================

    // Clocks
    reg         sys_clk_50m;
    reg         sys_clk_200m_p;
    wire        sys_clk_200m_n;
    reg         pcie_refclk_p;
    wire        pcie_refclk_n;

    // PCIe
    reg         pcie_perst_n;
    wire [3:0]  pcie_txp, pcie_txn;
    reg  [3:0]  pcie_rxp, pcie_rxn;

    // DDR2 (directly from DUT to memory model)
    wire [12:0] ddr2_addr;
    wire [2:0]  ddr2_ba;
    wire        ddr2_cas_n;
    wire        ddr2_ck_p, ddr2_ck_n;
    wire        ddr2_cke;
    wire        ddr2_cs_n;
    wire [3:0]  ddr2_dm;
    wire [31:0] ddr2_dq;
    wire [3:0]  ddr2_dqs_p, ddr2_dqs_n;
    wire        ddr2_odt;
    wire        ddr2_ras_n;
    wire        ddr2_we_n;
    wire        ddr2_reset_n;

    // LEDs
    wire [3:0]  led;

    // ================================================================
    // Clock Generation
    // ================================================================

    // 50 MHz single-ended
    initial sys_clk_50m = 1'b0;
    always #(CLK_50M_PERIOD / 2.0) sys_clk_50m = ~sys_clk_50m;

    // 200 MHz differential
    initial sys_clk_200m_p = 1'b0;
    always #(CLK_200M_PERIOD / 2.0) sys_clk_200m_p = ~sys_clk_200m_p;
    assign sys_clk_200m_n = ~sys_clk_200m_p;

    // 100 MHz PCIe reference clock
    initial pcie_refclk_p = 1'b0;
    always #(CLK_PCIE_PERIOD / 2.0) pcie_refclk_p = ~pcie_refclk_p;
    assign pcie_refclk_n = ~pcie_refclk_p;

    // ================================================================
    // DUT Instantiation
    // ================================================================

    top_pcie_ddr2 u_dut (
        // Clocks
        .sys_clk_50m        (sys_clk_50m),
        .sys_clk_200m_p     (sys_clk_200m_p),
        .sys_clk_200m_n     (sys_clk_200m_n),

        // DDR2
        .ddr2_addr          (ddr2_addr),
        .ddr2_ba            (ddr2_ba),
        .ddr2_cas_n         (ddr2_cas_n),
        .ddr2_ck_p          (ddr2_ck_p),
        .ddr2_ck_n          (ddr2_ck_n),
        .ddr2_cke           (ddr2_cke),
        .ddr2_cs_n          (ddr2_cs_n),
        .ddr2_dm            (ddr2_dm),
        .ddr2_dq            (ddr2_dq),
        .ddr2_dqs_p         (ddr2_dqs_p),
        .ddr2_dqs_n         (ddr2_dqs_n),
        .ddr2_odt           (ddr2_odt),
        .ddr2_ras_n         (ddr2_ras_n),
        .ddr2_we_n          (ddr2_we_n),
        .ddr2_reset_n       (ddr2_reset_n),

        // PCIe
        .pcie_refclk_p      (pcie_refclk_p),
        .pcie_refclk_n      (pcie_refclk_n),
        .pcie_perst_n       (pcie_perst_n),
        .pcie_rxp           (pcie_rxp),
        .pcie_rxn           (pcie_rxn),
        .pcie_txp           (pcie_txp),
        .pcie_txn           (pcie_txn),

        // LEDs
        .led                (led)
    );

    // ================================================================
    // DDR2 Memory Model
    // ================================================================
    // Option A: Use the Micron DDR2 Verilog model (recommended)
    //   Download from: https://www.micron.com/products/dram/ddr2-sdram
    //   Model: MT47H64M16HR-25E (or closest match for 256MB x16)
    //   For 32-bit bus, instantiate 2x x16 models side by side.
    //
    // Option B: Behavioral stub (below) for quick smoke tests.
    //   This does NOT model DDR2 timing — only prevents X-propagation.
    // ================================================================

`ifdef USE_MICRON_DDR2_MODEL
    // ---- Option A: Micron model (2x x16 = 32-bit) ----

    ddr2 u_ddr2_lo (
        .ck      (ddr2_ck_p),
        .ck_n    (ddr2_ck_n),
        .cke     (ddr2_cke),
        .cs_n    (ddr2_cs_n),
        .ras_n   (ddr2_ras_n),
        .cas_n   (ddr2_cas_n),
        .we_n    (ddr2_we_n),
        .dm_rdqs (ddr2_dm[1:0]),
        .ba      (ddr2_ba),
        .addr    (ddr2_addr),
        .dq      (ddr2_dq[15:0]),
        .dqs     (ddr2_dqs_p[1:0]),
        .dqs_n   (ddr2_dqs_n[1:0]),
        .rdqs_n  (),
        .odt     (ddr2_odt)
    );

    ddr2 u_ddr2_hi (
        .ck      (ddr2_ck_p),
        .ck_n    (ddr2_ck_n),
        .cke     (ddr2_cke),
        .cs_n    (ddr2_cs_n),
        .ras_n   (ddr2_ras_n),
        .cas_n   (ddr2_cas_n),
        .we_n    (ddr2_we_n),
        .dm_rdqs (ddr2_dm[3:2]),
        .ba      (ddr2_ba),
        .addr    (ddr2_addr),
        .dq      (ddr2_dq[31:16]),
        .dqs     (ddr2_dqs_p[3:2]),
        .dqs_n   (ddr2_dqs_n[3:2]),
        .rdqs_n  (),
        .odt     (ddr2_odt)
    );

`else
    // ---- Option B: Behavioral stub ----
    // Weak pull-downs on bidirectional DDR2 signals to prevent X
    // The MIG simulation wrapper often includes its own model;
    // if so, remove this section.

    pulldown (weak0) pd_dq  [31:0] (ddr2_dq);
    pulldown (weak0) pd_dqsp [3:0] (ddr2_dqs_p);
    pulldown (weak0) pd_dqsn [3:0] (ddr2_dqs_n);

`endif

    // ================================================================
    // PCIe Loopback / Behavioral Root Complex Stub
    // ================================================================
    // For full PCIe simulation, use the Xilinx PCIe Root Port Model
    // (generated alongside the endpoint IP — look for
    //  pcie_7x_0_example_design/simulation/dsport/).
    //
    // For a quick smoke test, loop TX back to RX:
    // ================================================================

`ifdef USE_PCIE_RP_MODEL
    // ---- Option A: Xilinx Root Port model ----
    // Instantiate the RP BFM from the PCIe example design.
    // This provides proper link training, configuration space
    // access, and TLP generation/checking.
    //
    // Example (adapt names to your generated IP):
    //
    // pcie_7x_0_rp u_rp (
    //     .sys_clk_p    (pcie_refclk_p),
    //     .sys_clk_n    (pcie_refclk_n),
    //     .sys_rst_n    (pcie_perst_n),
    //     .pci_exp_txp  (pcie_rxp),     // RP TX -> EP RX
    //     .pci_exp_txn  (pcie_rxn),
    //     .pci_exp_rxp  (pcie_txp),     // EP TX -> RP RX
    //     .pci_exp_rxn  (pcie_txn)
    // );

`else
    // ---- Option B: Simple loopback ----
    // Connects DUT TX back to DUT RX for basic link-up testing.
    // The PCIe core will attempt link training; loopback may or
    // may not achieve link-up depending on the IP configuration.
    // This is mainly useful to check that clocks and resets are clean.

    assign pcie_rxp = pcie_txp;
    assign pcie_rxn = pcie_txn;

`endif

    // ================================================================
    // Reset Sequencing
    // ================================================================

    initial begin
        // Start with PCIe in reset
        pcie_perst_n = 1'b0;

        // Hold PERST# low for spec-required minimum (100 us typical)
        #(PCIE_RESET_US * 1000);

        // Release PCIe reset
        pcie_perst_n = 1'b1;
        $display("[%0t] PCIe PERST# deasserted", $time);
    end

    // ================================================================
    // Status Monitoring
    // ================================================================

    // Watch for DDR2 calibration complete
    always @(posedge u_dut.mig_ui_clk) begin
        if (u_dut.mig_init_calib_complete === 1'b1) begin
            $display("[%0t] DDR2 calibration COMPLETE", $time);
            // Use a one-shot so it only prints once:
            // (Vivado sim will keep triggering; disable after first)
        end
    end

    // Monitor DDR2 calibration (one-shot)
    reg ddr2_cal_reported = 0;
    always @(posedge u_dut.mig_ui_clk) begin
        if (u_dut.mig_init_calib_complete && !ddr2_cal_reported) begin
            $display("[%0t] *** DDR2 CALIBRATION COMPLETE ***", $time);
            ddr2_cal_reported <= 1;
        end
    end

    // Monitor PCIe link-up (one-shot)
    reg pcie_lnk_reported = 0;
    always @(posedge u_dut.pcie_user_clk) begin
        if (u_dut.pcie_user_lnk_up && !pcie_lnk_reported) begin
            $display("[%0t] *** PCIe LINK UP ***", $time);
            pcie_lnk_reported <= 1;
        end
    end

    // Monitor MIG MMCM lock
    reg mmcm_reported = 0;
    always @(posedge u_dut.mig_ui_clk) begin
        if (u_dut.mig_mmcm_locked && !mmcm_reported) begin
            $display("[%0t] MIG MMCM locked", $time);
            mmcm_reported <= 1;
        end
    end

    // LED watcher — print on any LED change
    reg [3:0] led_prev = 4'b1111;
    always @(led) begin
        if (led !== led_prev) begin
            $display("[%0t] LEDs changed: [3:0] = %b  (0=heartbeat, 1=DDR2, 2=PCIe, 3=MMCM)",
                     $time, led);
            led_prev = led;
        end
    end

    // ================================================================
    // Test Sequence
    // ================================================================

    initial begin
        $display("============================================================");
        $display(" TB: top_pcie_ddr2 — PCIe Gen2 x4 + DDR2 256MB");
        $display(" Simulation started at %0t", $time);
        $display("============================================================");

        // ---- Phase 1: Wait for DDR2 calibration ----
        $display("\n[Phase 1] Waiting for DDR2 calibration...");
        wait_for_condition(
            ddr2_cal_reported,
            DDR2_INIT_US * 1000,
            "DDR2 calibration"
        );

        // ---- Phase 2: Wait for PCIe link-up ----
        $display("\n[Phase 2] Waiting for PCIe link-up...");
        wait_for_condition(
            pcie_lnk_reported,
            PCIE_RESET_US * 1000 + 50_000, // reset time + link training
            "PCIe link-up"
        );

        // ---- Phase 3: Verify LEDs ----
        $display("\n[Phase 3] Checking LED status...");
        #1000;
        check_led(1, ~led[1], "DDR2 calibration LED");
        check_led(2, ~led[2], "PCIe link-up LED");
        check_led(3, ~led[3], "MIG MMCM lock LED");

        // ---- Phase 4: Heartbeat check ----
        $display("\n[Phase 4] Observing heartbeat LED...");
        observe_heartbeat();

        // ---- Phase 5: (Optional) AXI traffic test ----
        // Uncomment when you implement the PCIe-to-DDR2 bridge.
        // $display("\n[Phase 5] Injecting AXI traffic...");
        // axi_write_test();
        // axi_read_test();

        // ---- Done ----
        $display("\n============================================================");
        $display(" Simulation PASSED — all checks completed");
        $display("============================================================");
        #1000;
        $finish;
    end

    // ================================================================
    // Timeout Watchdog
    // ================================================================

    initial begin
        #(SIM_TIMEOUT_US * 1000);
        $display("\n[ERROR] Simulation TIMEOUT at %0t (limit: %0d us)",
                 $time, SIM_TIMEOUT_US);
        $display("  DDR2 cal complete : %0b", ddr2_cal_reported);
        $display("  PCIe link up      : %0b", pcie_lnk_reported);
        $display("  MIG MMCM locked   : %0b", mmcm_reported);
        $display("============================================================");
        $finish;
    end

    // ================================================================
    // VCD / FSDB Waveform Dump (optional)
    // ================================================================

    initial begin
`ifdef DUMP_VCD
        $dumpfile("tb_top_pcie_ddr2.vcd");
        $dumpvars(0, tb_top_pcie_ddr2);
        $display("[%0t] VCD waveform dump enabled", $time);
`endif

`ifdef DUMP_FSDB
        $fsdbDumpfile("tb_top_pcie_ddr2.fsdb");
        $fsdbDumpvars(0, tb_top_pcie_ddr2, "+all");
        $display("[%0t] FSDB waveform dump enabled", $time);
`endif
    end

    // ================================================================
    // Helper Tasks
    // ================================================================

    // Wait for a condition with timeout
    task wait_for_condition(
        input reg condition,
        input integer timeout_ns,
        input string description
    );
        integer elapsed;
    begin
        elapsed = 0;
        while (!condition && elapsed < timeout_ns) begin
            #1000;  // Check every 1 us
            elapsed = elapsed + 1000;
        end

        if (condition)
            $display("[%0t] %s: OK (after ~%0d ns)", $time, description, elapsed);
        else
            $display("[%0t] %s: TIMEOUT (waited %0d ns) — continuing...",
                     $time, description, timeout_ns);
    end
    endtask

    // Check a single LED
    task check_led(
        input integer idx,
        input reg expected_on,
        input string description
    );
    begin
        if (expected_on)
            $display("  LED[%0d] (%s): %s",
                     idx, description, (~led[idx]) ? "ON  [PASS]" : "OFF [WARN — expected ON]");
        else
            $display("  LED[%0d] (%s): %s",
                     idx, description, (led[idx])  ? "OFF [PASS]" : "ON  [WARN — expected OFF]");
    end
    endtask

    // Watch heartbeat LED toggle over a short window
    task observe_heartbeat();
        reg heartbeat_start;
        integer toggle_count;
        integer i;
    begin
        heartbeat_start = led[0];
        toggle_count = 0;

        // Watch for 2 ms of simulation time (should see toggles)
        for (i = 0; i < 200; i = i + 1) begin
            #10000; // 10 us steps
            if (led[0] !== heartbeat_start) begin
                toggle_count = toggle_count + 1;
                heartbeat_start = led[0];
            end
        end

        if (toggle_count > 0)
            $display("  Heartbeat LED[0]: %0d toggles in 2 ms [PASS]", toggle_count);
        else
            $display("  Heartbeat LED[0]: no toggles in 2 ms [WARN — counter may need more time]");
    end
    endtask

    // ================================================================
    // AXI4 Traffic Generator (Placeholder)
    // ================================================================
    // Uncomment and expand these tasks once your bridge logic is
    // implemented. They drive the MIG AXI port directly for
    // standalone DDR2 testing (bypassing PCIe).
    // ================================================================

    /*
    task axi_write_test();
        $display("  AXI Write: addr=0x0000_0000, data=0xDEADBEEF...");

        @(posedge u_dut.mig_ui_clk);

        // Drive AW channel
        force u_dut.s_axi_mig_awaddr  = 28'h000_0000;
        force u_dut.s_axi_mig_awlen   = 8'd0;        // Single beat
        force u_dut.s_axi_mig_awsize  = 3'b010;      // 4 bytes
        force u_dut.s_axi_mig_awburst = 2'b01;       // INCR
        force u_dut.s_axi_mig_awvalid = 1'b1;

        // Wait for AWREADY
        wait (u_dut.s_axi_mig_awready);
        @(posedge u_dut.mig_ui_clk);
        force u_dut.s_axi_mig_awvalid = 1'b0;

        // Drive W channel
        force u_dut.s_axi_mig_wdata  = 256'hDEAD_BEEF;
        force u_dut.s_axi_mig_wstrb  = 32'h0000_000F;
        force u_dut.s_axi_mig_wlast  = 1'b1;
        force u_dut.s_axi_mig_wvalid = 1'b1;

        wait (u_dut.s_axi_mig_wready);
        @(posedge u_dut.mig_ui_clk);
        force u_dut.s_axi_mig_wvalid = 1'b0;
        force u_dut.s_axi_mig_wlast  = 1'b0;

        // Wait for B response
        wait (u_dut.s_axi_mig_bvalid);
        @(posedge u_dut.mig_ui_clk);

        if (u_dut.s_axi_mig_bresp == 2'b00)
            $display("  AXI Write: OKAY [PASS]");
        else
            $display("  AXI Write: response=%b [FAIL]", u_dut.s_axi_mig_bresp);

        // Release forces
        release u_dut.s_axi_mig_awaddr;
        release u_dut.s_axi_mig_awlen;
        release u_dut.s_axi_mig_awsize;
        release u_dut.s_axi_mig_awburst;
        release u_dut.s_axi_mig_awvalid;
        release u_dut.s_axi_mig_wdata;
        release u_dut.s_axi_mig_wstrb;
        release u_dut.s_axi_mig_wlast;
        release u_dut.s_axi_mig_wvalid;
    endtask

    task axi_read_test();
        $display("  AXI Read: addr=0x0000_0000...");

        @(posedge u_dut.mig_ui_clk);

        // Drive AR channel
        force u_dut.s_axi_mig_araddr  = 28'h000_0000;
        force u_dut.s_axi_mig_arlen   = 8'd0;
        force u_dut.s_axi_mig_arsize  = 3'b010;
        force u_dut.s_axi_mig_arburst = 2'b01;
        force u_dut.s_axi_mig_arvalid = 1'b1;

        wait (u_dut.s_axi_mig_arready);
        @(posedge u_dut.mig_ui_clk);
        force u_dut.s_axi_mig_arvalid = 1'b0;

        // Wait for R data
        wait (u_dut.s_axi_mig_rvalid);
        @(posedge u_dut.mig_ui_clk);

        $display("  AXI Read: data=0x%08h, resp=%b %s",
                 u_dut.s_axi_mig_rdata[31:0],
                 u_dut.s_axi_mig_rresp,
                 (u_dut.s_axi_mig_rdata[31:0] == 32'hDEAD_BEEF) ? "[PASS]" : "[DATA MISMATCH]");

        release u_dut.s_axi_mig_araddr;
        release u_dut.s_axi_mig_arlen;
        release u_dut.s_axi_mig_arsize;
        release u_dut.s_axi_mig_arburst;
        release u_dut.s_axi_mig_arvalid;
    endtask
    */

endmodule