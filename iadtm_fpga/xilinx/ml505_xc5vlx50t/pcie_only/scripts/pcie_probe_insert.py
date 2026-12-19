#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Put pcie_probe inside the build's copy of Xilinx's Endpoint Block Plus v1.13.

Run after ../scripts/pcie_blk_fix.py has made that copy. Adds a pcie_probe instance to
pcie_top_wrapper (pcie_top.v), beside the hard block, and connects the hard block's
L0DLLVCSTATUS, which Xilinx leaves open. Nothing else in the core changes: the probe only
listens, and reads out through JTAG registers of its own.

Usage: pcie_probe_insert.py DIR      (the copy, e.g. build/pcie_blk)
"""
import pathlib
import sys

EDITS = [
    # The VC status port, and the net for it declared before its first use.
    ("wire   usrclk;\n", "wire   usrclk;\nwire [7:0] w_probe_vc_status;   // pcie_probe_insert.py\n"),
    (".L0DLLVCSTATUS                   (),", ".L0DLLVCSTATUS                   (w_probe_vc_status),"),
    ("`endif  //LINKTRAIN_DEBUG\n\nendmodule", """`endif  //LINKTRAIN_DEBUG

// pcie_probe_insert.py (HW-031)
pcie_probe u_probe
(   .i_core_clk    ( core_clk                ),
    .i_user_clk    ( user_clk                ),
    .i_rx_k        ( pipe_rx_data_k_out[0]   ),
    .i_rx_data     ( pipe_rx_data_l0_out     ),
    .i_tx_k        ( pipe_tx_data_k_l0       ),
    .i_tx_data     ( pipe_tx_data_l0         ),
    .i_ltssm       ( l0_ltssm_state          ),
    .i_mac_link_up ( l0_mac_link_up          ),
    .i_dl_up_down  ( l0_dl_up_down           ),
    .i_vc_status   ( w_probe_vc_status       ),
    .i_tc_status   ( llk_tc_status           ),
    .i_dll_error   ( l0_dll_error_vector     ),
    .i_mac_error   ( l0_rx_mac_link_error    ),
    .i_stats       ( {l0_stats_cfg_other_transmitted, l0_stats_cfg_other_received,
                      l0_stats_cfg_transmitted, l0_stats_cfg_received,
                      l0_stats_tlp_transmitted, l0_stats_tlp_received,
                      l0_stats_os_transmitted, l0_stats_os_received,
                      l0_stats_dllp_transmitted, l0_stats_dllp_received} ),
    .i_live        ( {l0_first_cfg_write_occurred, pipe_rxchanisaligned[0],
                      l0_mac_link_training, pipe_tx_elec_idle_l0,
                      pipe_rx_elec_idle_l0, user_reset_n, RESETDONE[0], PLLLKDET_OUT[0],
                      mux_crm_user_cfg_rst_n, mux_crm_urst_n, mux_crm_mgmt_rst_n,
                      mux_crm_nvrst_n, mux_crm_mac_rst_n, mux_crm_link_rst_n,
                      crm_do_hot_reset_n, clock_lock} ),
    .i_credit_sel  ( mgmt_stats_credit_sel   ),
    .i_credit      ( mgmt_stats_credit       ));

endmodule"""),
]


def main():
    path = pathlib.Path(sys.argv[1]) / "pcie_top.v"
    text = path.read_text()
    for old, new in EDITS:
        if text.count(old) != 1:
            sys.exit(f"pcie_probe_insert: {text.count(old)} matches, expected 1, in {path}: {old!r}")
        text = text.replace(old, new)
    path.write_text(text)


if __name__ == "__main__":
    main()
