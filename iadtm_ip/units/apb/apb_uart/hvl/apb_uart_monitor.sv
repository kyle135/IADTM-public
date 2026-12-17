// Author: Kyle D. Gilsdorf
class apb_uart_monitor extends uvm_component;
    `uvm_component_utils(apb_uart_monitor)

    apb_uart_vif_t vif;
    uvm_analysis_port #(apb_uart_seq_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db #(apb_uart_vif_t)::get(this, "", "apb_uart_vif", vif))
            `uvm_fatal("NOVIF", "apb_uart_monitor could not get apb_uart_vif")
    endfunction

    task run_phase(uvm_phase phase);
        apb_uart_seq_item item;
        logic [31:0] rd;
        logic err;
        begin
            forever begin
                @(posedge vif.clk);
                if (vif.pselx != '0 && vif.penable && vif.pready) begin
                    item = apb_uart_seq_item::type_id::create("item");
                    item.addr  = vif.paddr;
                    item.data  = vif.pwdata;
                    item.write = vif.pwrite;
                    item.strb  = vif.pstrb;
                    item.rdata = vif.prdata;
                    item.err   = vif.pslverr;
                    ap.write(item);
                end
            end
        end
    endtask

endclass : apb_uart_monitor
