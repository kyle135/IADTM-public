// Author: Kyle D. Gilsdorf

class my_test extends uvm_test;
	`uvm_component_utils(my_test);

	function new ( string name = "my_test", uvm_component parent = null );
		super.new(name, parent);
	endfunction


	my_env m_env;
	my_env_config_obj m_env_cfg;

	function void build_phase ( uvm_phase phase );
	begin
		m_env_cfg = my_env_config_obj::type_id::create("m_env_cfg");
		m_env = my_env::type_id::create("my_env", this);
		if ( !uvm_config_db #( virtual my_dut_interface )::get ( this, "" ,"DUT_IF", m_env_cfg.dut_if ) ) begin
			`uvm_error("TEST", "Failed to get virtual interface in test");
		end
		// ... // set other aspects of m_env_cfg
		uvm_config_db #( my_env_config_obj )::set ( this, "my_env", "m_env_cfg", m_env_cfg );
	end
	endfunction : build_phase

	task run_phase(uvm_phase phase);
	begin
		// details of the run_phase are omitted from this example
	end
	endtask : run_phase



endclass : my_test


