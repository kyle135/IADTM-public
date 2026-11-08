`ifndef __AXIM_AXIS_DMA_PREDICTOR__SVH
    `define __AXIM_AXIS_DMA_PREDICTOR__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_axis_dma_predictor
// Description:  UVM Predictor for axim_axis_dma testbench.
//               Receives DMA command items from the Monitor's drv_ap,
//               reads expected data from the interface's backdoor memory,
//               and generates expected AXI-Stream beat items for the ScoreBoard.
//
//               For each DMA command with addr + length, generates (length+1)
//               expected AXIS_BEAT items containing the data from memory.
//-----------------------------------------------------------------------------
class axim_axis_dma_predictor extends uvm_subscriber #(axim_axis_dma_sequence_item);
    typedef axim_axis_dma_predictor this_type_t;
    `uvm_component_utils(axim_axis_dma_predictor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual axim_axis_dma_interface                       dma_intf;
    axim_axis_dma_config                                  dma_cfg;
    uvm_analysis_port #(axim_axis_dma_sequence_item)       expected_port;

    //-------------------------------------------------------------------------
    // Statistics
    //-------------------------------------------------------------------------
    int unsigned transfer_count;
    int unsigned total_beats_predicted;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "axim_axis_dma_predictor", uvm_component parent);
        super.new(name, parent);
        expected_port          = new("expected_port", this);
        transfer_count         = 0;
        total_beats_predicted  = 0;
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual axim_axis_dma_interface)::get(this, "", "dma_intf", dma_intf))
            `uvm_fatal("axim_axis_dma_predictor", {"Virtual interface must be set for ", get_full_name(), ".dma_intf"});
        if (!uvm_config_db#(axim_axis_dma_config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("axim_axis_dma_predictor", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});
    end
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // write — Called by Monitor's drv_ap when a DMA command is detected
    //
    // Generates (length+1) expected AXIS_BEAT items by reading from the
    // interface's backdoor memory. Each beat corresponds to one AXI data
    // word at sequential addresses starting from the DMA base address.
    //
    // Memory addressing:
    //   word_addr = (base_addr >> ADDR_LSB) + beat_index
    //   where ADDR_LSB = $clog2(AXD/8) = 3 for 64-bit data
    //-------------------------------------------------------------------------
    // The argument keeps uvm_subscriber's name, t: an override may not rename it (vlog-2911).
    virtual function void write(axim_axis_dma_sequence_item t);
        axim_axis_dma_sequence_item item;
        axim_axis_dma_sequence_item expected_beat;
        int unsigned num_beats;
        int unsigned word_base;
    begin
        item = t;
        if (item.kind != axim_axis_dma_sequence_item::DMA_CMD) begin
            `uvm_warning("axim_axis_dma_predictor",
                $sformatf("Received non-DMA_CMD item (kind=%s), ignoring", item.kind.name()))
            return;
        end

        num_beats = int'(item.length) + 1;
        word_base = item.addr >> ADDR_LSB;
        transfer_count++;

        `uvm_info("axim_axis_dma_predictor",
            $sformatf("Predicting %0d beats for DMA[%0d]: addr=0x%08X length=%0d",
                      num_beats, transfer_count, item.addr, item.length), UVM_MEDIUM)

        for (int i = 0; i < num_beats; i++) begin
            expected_beat = axim_axis_dma_sequence_item::type_id::create("expected_beat");
            expected_beat.kind       = axim_axis_dma_sequence_item::AXIS_BEAT;
            expected_beat.data       = dma_intf.backdoor_mem[word_base + i];
            expected_beat.beat_index = total_beats_predicted + i;
            expected_port.write(expected_beat);
        end

        total_beats_predicted += num_beats;
    end
    endfunction : write

    virtual function void report_phase(uvm_phase phase);
        `uvm_info(get_type_name(), $sformatf(
            "\n.----------------------------------------------.\n" ,
              "| axim_axis_dma Predictor Summary           |\n" ,
              ":----------------------------------------------:\n" ,
              "| Transfers  : %5d                           |\n"  ,  transfer_count,
              "| Beats      : %5d                           |\n"  ,  total_beats_predicted,
              "'----------------------------------------------'\n"),
            UVM_LOW)
    endfunction : report_phase

endclass : axim_axis_dma_predictor
`endif // __AXIM_AXIS_DMA_PREDICTOR__SVH
