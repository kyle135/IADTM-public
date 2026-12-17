// Author: Kyle D. Gilsdorf
class apb_ps2_controller_monitor extends uvm_component;
    `uvm_component_utils(apb_ps2_controller_monitor)

    apb_ps2_vif_t vif;
    uvm_analysis_port #(apb_ps2_controller_seq_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db #(apb_ps2_vif_t)::get(this, "", "apb_ps2_vif", vif))
            `uvm_fatal("NOVIF", "apb_ps2_controller_monitor could not get apb_ps2_vif")
    endfunction

    task run_phase(uvm_phase phase);
        apb_ps2_controller_seq_item item;
        begin
            forever begin
                @(posedge vif.clk);
                if (vif.pselx != '0 && vif.penable && vif.pready) begin
                    item = apb_ps2_controller_seq_item::type_id::create("item");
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

endclass : apb_ps2_controller_monitor