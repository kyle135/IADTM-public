// Author: Kyle D. Gilsdorf
class apb_uart_test extends uvm_test;
    `uvm_component_utils(apb_uart_test)

    apb_uart_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = apb_uart_env::type_id::create("env", this);
    endfunction

    task run_phase(uvm_phase phase);
        apb_uart_smoke_seq seq;
        byte unsigned rx_byte;
        begin
            phase.raise_objection(this);

            `uvm_info("TEST", "Starting APB UART UVM smoke", UVM_LOW)

            repeat (4) @(posedge env.agent.monitor.vif.clk);
            env.agent.monitor.vif.presetn = 1'b1;

            seq = apb_uart_smoke_seq::type_id::create("seq");
            seq.start(env.agent.sequencer);

            repeat (1200) @(posedge env.agent.monitor.vif.clk);
            if (env.agent.monitor.vif.txd !== 1'b0)
                `uvm_error("UART", "TXD never dropped low after starting transmit")
            else
                `uvm_info("UART", "Observed TXD start bit", UVM_LOW)

            env.agent.monitor.vif.rxd = 1'b0;
            repeat (104) @(posedge env.agent.monitor.vif.clk);
            rx_byte = 8'h5A;
            for (int bit_idx = 0; bit_idx < 8; bit_idx++) begin
                env.agent.monitor.vif.rxd = rx_byte[bit_idx];
                repeat (104) @(posedge env.agent.monitor.vif.clk);
            end
            env.agent.monitor.vif.rxd = 1'b1;
            repeat (208) @(posedge env.agent.monitor.vif.clk);

            phase.drop_objection(this);
        end
    endtask

endclass : apb_uart_test
