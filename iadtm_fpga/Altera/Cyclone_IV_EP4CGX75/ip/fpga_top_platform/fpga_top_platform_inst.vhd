	component fpga_top_platform is
		port (
			pcie_hard_ip_0_rx_in_rx_datain_0 : in std_logic := 'X'; -- rx_datain_0
			pcie_hard_ip_0_rx_in_rx_datain_1 : in std_logic := 'X'; -- rx_datain_1
			pcie_hard_ip_0_rx_in_rx_datain_2 : in std_logic := 'X'; -- rx_datain_2
			pcie_hard_ip_0_rx_in_rx_datain_3 : in std_logic := 'X'; -- rx_datain_3
			pcie_hard_ip_0_refclk_export     : in std_logic := 'X'; -- export
			altmemddr_0_refclk_clk           : in std_logic := 'X'; -- clk
			pcie_hard_ip_0_pcie_rstn_export  : in std_logic := 'X'  -- export
		);
	end component fpga_top_platform;

	u0 : component fpga_top_platform
		port map (
			pcie_hard_ip_0_rx_in_rx_datain_0 => CONNECTED_TO_pcie_hard_ip_0_rx_in_rx_datain_0, --     pcie_hard_ip_0_rx_in.rx_datain_0
			pcie_hard_ip_0_rx_in_rx_datain_1 => CONNECTED_TO_pcie_hard_ip_0_rx_in_rx_datain_1, --                         .rx_datain_1
			pcie_hard_ip_0_rx_in_rx_datain_2 => CONNECTED_TO_pcie_hard_ip_0_rx_in_rx_datain_2, --                         .rx_datain_2
			pcie_hard_ip_0_rx_in_rx_datain_3 => CONNECTED_TO_pcie_hard_ip_0_rx_in_rx_datain_3, --                         .rx_datain_3
			pcie_hard_ip_0_refclk_export     => CONNECTED_TO_pcie_hard_ip_0_refclk_export,     --    pcie_hard_ip_0_refclk.export
			altmemddr_0_refclk_clk           => CONNECTED_TO_altmemddr_0_refclk_clk,           --       altmemddr_0_refclk.clk
			pcie_hard_ip_0_pcie_rstn_export  => CONNECTED_TO_pcie_hard_ip_0_pcie_rstn_export   -- pcie_hard_ip_0_pcie_rstn.export
		);

