//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_predictor
// Description:  Pure SystemVerilog golden model for apb_memory_interface.
//               Maintains an internal memory model that mirrors SimpleMemory.
//               For writes: applies byte-strobe masking to update internal mem.
//               For reads: returns expected data from internal memory model.
//               No DPI-C needed — the logic is straightforward.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_PREDICTOR__SVH
    `define __APBMEMORYINTERFACE_PREDICTOR__SVH
class apb_memory_interface_predictor extends uvm_subscriber #(apb_memory_interface_sequence_item);
    typedef apb_memory_interface_predictor this_type_t;
    `uvm_component_utils(apb_memory_interface_predictor);
    uvm_analysis_port #(apb_memory_interface_sequence_item) expected_port;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer D = 32;
    parameter integer N = 1024;
    parameter integer A = 10;
    parameter integer B = D / 8;

    //-------------------------------------------------------------------------
    // Internal State — mirrors SimpleMemory
    //-------------------------------------------------------------------------
    logic [D-1:0] mem [0:N-1];

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_memory_interface_predictor", uvm_component parent = null);
        super.new(name, parent);
        // Initialize memory model to all zeros (matches SimpleMemory reset)
        foreach (mem[i]) mem[i] = {D{1'b0}};
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
    end
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // write — computes expected response for each APB transaction
    //
    // For writes:
    //   Apply byte-strobe masking to internal memory model.
    //   Expected rdata is don't-care (set to 0 — scoreboard skips comparison).
    //   Expected slverr is 0 (no error).
    //
    // For reads:
    //   Look up internal memory model at the given address.
    //   Expected rdata is the stored value.
    //   Expected slverr is 0 (no error).
    //-------------------------------------------------------------------------
    virtual function void write(apb_memory_interface_sequence_item t);
    apb_memory_interface_sequence_item item;
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin
            if (item.write) begin
                //─── Write: apply byte-strobe masking ────────────
                for (int i = 0; i < B; i++) begin
                    if (item.strb[i]) begin
                        mem[item.addr][i*8 +: 8] = item.wdata[i*8 +: 8];
                    end
                end
                item.rdata  = mem[item.addr]; // Return merged value for debug
                item.slverr = 1'b0;
            end else begin
                //─── Read: return expected value from model ──────
                item.rdata  = mem[item.addr];
                item.slverr = 1'b0;
            end

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : apb_memory_interface_predictor
`endif // __APBMEMORYINTERFACE_PREDICTOR__SVH
