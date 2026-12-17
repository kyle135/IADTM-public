// Author: Kyle D. Gilsdorf
class apb_ps2_controller_test extends uvm_test;
    `uvm_component_utils(apb_ps2_controller_test)

    localparam logic [7:0] ADDR_DATA    = 8'h00;
    localparam logic [7:0] ADDR_STATUS  = 8'h04;
    localparam logic [7:0] ADDR_CONTROL = 8'h08;

    apb_ps2_controller_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = apb_ps2_controller_env::type_id::create("env", this);
    endfunction

    task run_phase(uvm_phase phase);
        apb_ps2_controller_smoke_seq seq;
        logic [31:0] rd;
        logic err;
        byte unsigned rx_byte;
        begin
            phase.raise_objection(this);

            `uvm_info("TEST", "Starting APB PS/2 controller UVM smoke", UVM_LOW)

            repeat (4) @(posedge env.agent.monitor.vif.clk);
            env.agent.monitor.vif.presetn = 1'b1;
            repeat (2) @(posedge env.agent.monitor.vif.clk);

            seq = apb_ps2_controller_smoke_seq::type_id::create("enable_irq_seq");
            seq.control_value = 32'h0000_0001;
            seq.start(env.agent.sequencer);

            env.agent.monitor.vif.ps2_send_byte(8'h5A, 1'b0, 1'b0);
            repeat (2) @(posedge env.agent.monitor.vif.clk);

            env.agent.monitor.vif.apb_read(ADDR_STATUS, rd, err);
            if (err || (rd[0] !== 1'b1) || (rd[1] !== 1'b0) || (rd[2] !== 1'b0))
                `uvm_error("STATUS", $sformatf("valid frame status mismatch err=%0b rd=0x%08h", err, rd))
            else
                `uvm_info("STATUS", "Observed valid PS/2 frame", UVM_LOW)

            if (env.agent.monitor.vif.irq !== 1'b1)
                `uvm_error("IRQ", "IRQ did not assert after valid frame")
            else
                `uvm_info("IRQ", "Observed IRQ assertion", UVM_LOW)

            env.agent.monitor.vif.apb_read(ADDR_DATA, rd, err);
            if (err || rd !== 32'h0000_005A)
                `uvm_error("DATA", $sformatf("data pop mismatch err=%0b rd=0x%08h", err, rd))

            if (env.agent.monitor.vif.irq !== 1'b0)
                `uvm_error("IRQ", "IRQ did not clear after data read")

            env.agent.monitor.vif.ps2_send_byte(8'h33, 1'b1, 1'b0);
            repeat (2) @(posedge env.agent.monitor.vif.clk);
            env.agent.monitor.vif.apb_read(ADDR_STATUS, rd, err);
            if (err || (rd[1] !== 1'b1))
                `uvm_error("STATUS", $sformatf("parity error not set err=%0b rd=0x%08h", err, rd))

            seq = apb_ps2_controller_smoke_seq::type_id::create("clear_errors_seq");
            seq.control_value = 32'h0000_0003;
            seq.start(env.agent.sequencer);

            env.agent.monitor.vif.apb_read(ADDR_STATUS, rd, err);
            if (err || (rd[1] !== 1'b0) || (rd[2] !== 1'b0))
                `uvm_error("STATUS", $sformatf("error clear mismatch err=%0b rd=0x%08h", err, rd))

            env.agent.monitor.vif.ps2_send_byte(8'hA1, 1'b0, 1'b0);
            env.agent.monitor.vif.ps2_send_byte(8'hB2, 1'b0, 1'b0);
            repeat (2) @(posedge env.agent.monitor.vif.clk);
            env.agent.monitor.vif.apb_read(ADDR_STATUS, rd, err);
            if (err || (rd[3] !== 1'b1))
                `uvm_error("STATUS", $sformatf("overflow not set err=%0b rd=0x%08h", err, rd))

            env.agent.monitor.vif.apb_read(ADDR_DATA, rd, err);
            if (err || rd !== 32'h0000_00A1)
                `uvm_error("DATA", $sformatf("overflow retained byte mismatch err=%0b rd=0x%08h", err, rd))

            env.agent.monitor.vif.apb_read(8'h7C, rd, err);
            if (!err)
                `uvm_error("PSLVERR", "invalid address did not raise PSLVERR")

            rx_byte = 8'h00;
            if (rd[7:0] !== rx_byte)
                `uvm_info("COVER", "Readback completed", UVM_LOW)

            phase.drop_objection(this);
        end
    endtask

endclass : apb_ps2_controller_test