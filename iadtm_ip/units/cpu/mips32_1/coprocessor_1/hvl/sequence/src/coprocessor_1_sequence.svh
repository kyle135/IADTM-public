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

    task body();
    coprocessor_1_sequence_item item;
    bit          r_en;
    bit          r_we;
    bit          r_cwe;
    logic [4:0]  r_ca;
    begin
        item = coprocessor_1_sequence_item::type_id::create("item");

        // Reset values: FIR, FCSR = 0 (FCC = 0), unimplemented control registers read 0
        `uvm_do_with(item, {cp1_ctrl_addr == 5'd0;  cp1_ctrl_we == 1'b0; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_addr == 5'd31; cp1_ctrl_we == 1'b0; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_addr == 5'd25; cp1_ctrl_we == 1'b0; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_addr == 5'd28; cp1_ctrl_we == 1'b0; cp1_en == 1'b0;})

        // MFC1 of every FPR after reset (all zero)
        for (int a = 0; a < 32; a++)
            `uvm_do_with(item, {cp1_en == 1'b1; cp1_we == 1'b0; cp1_addr == a; cp1_ctrl_we == 1'b0;})

        // MTC1 a distinct value to every FPR, then MFC1 each back
        for (int a = 0; a < 32; a++)
            `uvm_do_with(item, {cp1_en == 1'b1; cp1_we == 1'b1; cp1_addr == a;
                                cp1_wdata == (32'hC1A5_0000 | (a << 8) | a); cp1_ctrl_we == 1'b0;})
        for (int a = 31; a >= 0; a--)
            `uvm_do_with(item, {cp1_en == 1'b1; cp1_we == 1'b0; cp1_addr == a; cp1_ctrl_we == 1'b0;})

        // The read in a write cycle shows the old value; the next cycle shows the new one
        `uvm_do_with(item, {cp1_en == 1'b1; cp1_we == 1'b1; cp1_addr == 5'd5; cp1_wdata == 32'h0123_4567; cp1_ctrl_we == 1'b0;})
        `uvm_do_with(item, {cp1_en == 1'b1; cp1_we == 1'b1; cp1_addr == 5'd5; cp1_wdata == 32'h89AB_CDEF; cp1_ctrl_we == 1'b0;})
        `uvm_do_with(item, {cp1_en == 1'b1; cp1_we == 1'b0; cp1_addr == 5'd5; cp1_ctrl_we == 1'b0;})

        // cp1_we without cp1_en writes nothing
        `uvm_do_with(item, {cp1_en == 1'b0; cp1_we == 1'b1; cp1_addr == 5'd7; cp1_wdata == 32'hDEAD_BEEF; cp1_ctrl_we == 1'b0;})
        `uvm_do_with(item, {cp1_en == 1'b1; cp1_we == 1'b0; cp1_addr == 5'd7; cp1_ctrl_we == 1'b0;})

        // CTC1/CFC1 of FCSR; FCC[7:0] follows FCSR[31:25] and FCSR[23]
        `uvm_do_with(item, {cp1_ctrl_we == 1'b1; cp1_ctrl_addr == 5'd31; cp1_ctrl_wdata == 32'hFFFF_FFFF; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_we == 1'b0; cp1_ctrl_addr == 5'd31; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_we == 1'b1; cp1_ctrl_addr == 5'd31; cp1_ctrl_wdata == 32'h0280_0000; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_we == 1'b1; cp1_ctrl_addr == 5'd31; cp1_ctrl_wdata == 32'h5555_5555; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_we == 1'b1; cp1_ctrl_addr == 5'd31; cp1_ctrl_wdata == 32'hAAAA_AAAA; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_we == 1'b0; cp1_ctrl_addr == 5'd31; cp1_en == 1'b0;})

        // CTC1 to FIR or an unimplemented control register changes nothing
        `uvm_do_with(item, {cp1_ctrl_we == 1'b1; cp1_ctrl_addr == 5'd0;  cp1_ctrl_wdata == 32'hFFFF_FFFF; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_we == 1'b0; cp1_ctrl_addr == 5'd0;  cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_we == 1'b1; cp1_ctrl_addr == 5'd25; cp1_ctrl_wdata == 32'h1234_5678; cp1_en == 1'b0;})
        `uvm_do_with(item, {cp1_ctrl_we == 1'b0; cp1_ctrl_addr == 5'd31; cp1_en == 1'b0;})

        // MTC1 and CTC1 in the same cycle
        `uvm_do_with(item, {cp1_en == 1'b1; cp1_we == 1'b1; cp1_addr == 5'd31; cp1_wdata == 32'h3F80_0000;
                            cp1_ctrl_we == 1'b1; cp1_ctrl_addr == 5'd31; cp1_ctrl_wdata == 32'h0000_0003;})
        `uvm_do_with(item, {cp1_en == 1'b1; cp1_we == 1'b0; cp1_addr == 5'd31; cp1_ctrl_we == 1'b0; cp1_ctrl_addr == 5'd31;})

        // Random register traffic. The choices are made here and passed as equalities,
        // because a dist on cp1_en would let the item's soft idle constraint win.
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
            `uvm_do_with(item, {cp1_en == r_en; cp1_we == r_we; cp1_ctrl_we == r_cwe; cp1_ctrl_addr == r_ca;})
        end

        // Idle cycles to finish
        repeat (4) `uvm_do_with(item, {cp1_en == 1'b0; cp1_we == 1'b0; cp1_ctrl_we == 1'b0;})
    end
    endtask : body

endclass : coprocessor_1_sequence
`endif // __COPROCESSOR_1_SEQUENCE__SVH
