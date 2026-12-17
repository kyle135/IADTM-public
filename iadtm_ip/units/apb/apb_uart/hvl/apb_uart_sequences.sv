// Author: Kyle D. Gilsdorf
class apb_uart_smoke_seq extends uvm_sequence #(apb_uart_seq_item);
    `uvm_object_utils(apb_uart_smoke_seq)

    function new(string name = "apb_uart_smoke_seq");
        super.new(name);
    endfunction

    task body();
        apb_uart_seq_item item;
        item = apb_uart_seq_item::type_id::create("baud_write");
        item.addr  = 8'h04;
        item.data  = 32'd9600;
        item.write = 1'b1;
        item.strb  = 4'hF;
        start_item(item);
        finish_item(item);

        item = apb_uart_seq_item::type_id::create("txdata_write");
        item.addr  = 8'h00;
        item.data  = 32'h0000_00A5;
        item.write = 1'b1;
        item.strb  = 4'hF;
        start_item(item);
        finish_item(item);

        item = apb_uart_seq_item::type_id::create("ctrl_write");
        item.addr  = 8'h08;
        item.data  = 32'h0000_010F;
        item.write = 1'b1;
        item.strb  = 4'hF;
        start_item(item);
        finish_item(item);

        item = apb_uart_seq_item::type_id::create("status_read");
        item.addr  = 8'h0C;
        item.write = 1'b0;
        item.strb  = 4'hF;
        start_item(item);
        finish_item(item);
    endtask

endclass : apb_uart_smoke_seq