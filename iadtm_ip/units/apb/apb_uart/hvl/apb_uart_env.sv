// Author: Kyle D. Gilsdorf
class apb_uart_env extends uvm_env;
    `uvm_component_utils(apb_uart_env)

    apb_uart_agent agent;
    uvm_tlm_analysis_fifo #(apb_uart_seq_item) fifo;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        uvm_config_db #(uvm_active_passive_enum)::set(this, "agent", "is_active", UVM_ACTIVE);
        agent = apb_uart_agent::type_id::create("agent", this);
        fifo  = new("fifo", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        agent.ap.connect(fifo.analysis_export);
    endfunction

endclass : apb_uart_env
