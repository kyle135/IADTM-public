// Author: Kyle D. Gilsdorf
class apb_ps2_controller_driver extends uvm_driver #(apb_ps2_controller_seq_item);
    `uvm_component_utils(apb_ps2_controller_driver)

    apb_ps2_vif_t vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(apb_ps2_vif_t)::get(this, "", "apb_ps2_vif", vif))
            `uvm_fatal("NOVIF", "apb_ps2_controller_driver could not get apb_ps2_vif")
    endfunction

    task run_phase(uvm_phase phase);
        apb_ps2_controller_seq_item item;
        logic err;
        logic [31:0] rd;
        begin
            vif.apb_idle();
            forever begin
                seq_item_port.get_next_item(item);
                if (item.write) begin
                    vif.apb_write(item.addr, item.data, item.strb, err);
                    item.err = err;
                    item.rdata = '0;
                end else begin
                    vif.apb_read(item.addr, rd, err);
                    item.rdata = rd;
                    item.err   = err;
                end
                seq_item_port.item_done();
            end
        end
    endtask

endclass : apb_ps2_controller_driver