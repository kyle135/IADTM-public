//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_sequence
// Description:  UVM Sequence for coprocessor_1 verification.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_1_SEQUENCE__SVH
    `define __COPROCESSOR_1_SEQUENCE__SVH
class coprocessor_1_sequence extends uvm_sequence #(coprocessor_1_sequence_item);
    typedef coprocessor_1_sequence this_type_t;
    `uvm_object_utils(coprocessor_1_sequence)

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_sequence");
        super.new(name);
    endfunction : new

    // Register-access stimulus (VER-040; the body used to be empty, so the run phase
    // ended at time 0 with nothing compared). FP arithmetic is not driven here: the
    // bench ties cp1_fp_* off, and mips32_1_exception_tb covers the conversions.
    parameter integer T = 200;          // Random register-traffic cycles

    // One cycle of stimulus. The fields are set directly, not by randomize() with
    // constraints: Verilator needs an external SMT solver (z3/cvc5) for constrained
    // randomization, and without one every randomize() failed, so the bench drove only
    // idle cycles. A field the caller does not care about gets $urandom.
    task automatic send(input logic        en,
                        input logic        we,
                        input logic [4:0]  addr,
                        input logic [31:0] wdata,
                        input logic        ctrl_we,
                        input logic [4:0]  ctrl_addr,
                        input logic [31:0] ctrl_wdata);
        coprocessor_1_sequence_item item;
        item = coprocessor_1_sequence_item::type_id::create("item");
        start_item(item);
        item.cp1_en         = en;
        item.cp1_we         = we;
        item.cp1_addr       = addr;
        item.cp1_wdata      = wdata;
        item.cp1_ctrl_we    = ctrl_we;
        item.cp1_ctrl_addr  = ctrl_addr;
        item.cp1_ctrl_wdata = ctrl_wdata;
        finish_item(item);
    endtask : send

    task body();
    bit          r_en;
    bit          r_we;
    bit          r_cwe;
    logic [4:0]  r_ca;
    begin
        // Reset values: FIR, FCSR = 0 (FCC = 0), unimplemented control registers read 0
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b0, 5'd0, $urandom);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b0, 5'd31, $urandom);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b0, 5'd25, $urandom);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b0, 5'd28, $urandom);

        // MFC1 of every FPR after reset (all zero)
        for (int a = 0; a < 32; a++)
            send(1'b1, 1'b0, a, $urandom, 1'b0, 5'($urandom), $urandom);

        // MTC1 a distinct value to every FPR, then MFC1 each back
        for (int a = 0; a < 32; a++)
            send(1'b1, 1'b1, a, (32'hC1A5_0000 | (a << 8) | a), 1'b0, 5'($urandom), $urandom);
        for (int a = 31; a >= 0; a--)
            send(1'b1, 1'b0, a, $urandom, 1'b0, 5'($urandom), $urandom);

        // The read in a write cycle shows the old value; the next cycle shows the new one
        send(1'b1, 1'b1, 5'd5, 32'h0123_4567, 1'b0, 5'($urandom), $urandom);
        send(1'b1, 1'b1, 5'd5, 32'h89AB_CDEF, 1'b0, 5'($urandom), $urandom);
        send(1'b1, 1'b0, 5'd5, $urandom, 1'b0, 5'($urandom), $urandom);

        // cp1_we without cp1_en writes nothing
        send(1'b0, 1'b1, 5'd7, 32'hDEAD_BEEF, 1'b0, 5'($urandom), $urandom);
        send(1'b1, 1'b0, 5'd7, $urandom, 1'b0, 5'($urandom), $urandom);

        // CTC1/CFC1 of FCSR; FCC[7:0] follows FCSR[31:25] and FCSR[23]
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b1, 5'd31, 32'hFFFF_FFFF);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b0, 5'd31, $urandom);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b1, 5'd31, 32'h0280_0000);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b1, 5'd31, 32'h5555_5555);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b1, 5'd31, 32'hAAAA_AAAA);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b0, 5'd31, $urandom);

        // CTC1 to FIR or an unimplemented control register changes nothing
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b1, 5'd0, 32'hFFFF_FFFF);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b0, 5'd0, $urandom);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b1, 5'd25, 32'h1234_5678);
        send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b0, 5'd31, $urandom);

        // MTC1 and CTC1 in the same cycle
        send(1'b1, 1'b1, 5'd31, 32'h3F80_0000, 1'b1, 5'd31, 32'h0000_0003);
        send(1'b1, 1'b0, 5'd31, $urandom, 1'b0, 5'd31, $urandom);

        // Random register traffic. The choices are made here with $urandom.
        repeat (T) begin
            r_en  = ($urandom_range(3) != 0);
            r_we  = $urandom_range(1);
            r_cwe = ($urandom_range(3) == 0);
            case ($urandom_range(4))
                0:       r_ca = 5'd0;
                1:       r_ca = 5'd25;
                2:       r_ca = 5'd26;
                3:       r_ca = 5'd28;
                default: r_ca = 5'd31;
            endcase
            send(r_en, r_we, 5'($urandom), $urandom, r_cwe, r_ca, $urandom);
        end

        // Idle cycles to finish
        repeat (4) send(1'b0, 1'b0, 5'($urandom), $urandom, 1'b0, 5'($urandom), $urandom);
    end
    endtask : body

endclass : coprocessor_1_sequence
`endif // __COPROCESSOR_1_SEQUENCE__SVH
