// Author: Kyle D. Gilsdorf
package logical_hvl_pkg;
	import uvm_pkg::*;
	`include "uvm_macros.svh"

	virtual logical_interface v_LogicalInterface;

	typedef enum int {
		BehavioralLogicalNOT,
		BehavioralLogicalNAND,
		BehavioralLogicalAND,
		BehavioralLogicalOR,
		BehavioralLogicalLT,
		BehavioralLogicalLTEQ,
		BehavioralLogicalGT,
		BehavioralLogicalGTEQ,
		BehavioralLogicalEQ,
		BehavioralLogicalNEQ,
		DataFlowLogicalNOT,
		DataFlowLogicalAND,
		DataFlowLogicalNAND,
		DataFlowLogicalOR,
		DataFlowLogicalLT,
		DataFlowLogicalLTEQ,
		DataFlowLogicalGT,
		DataFlowLogicalGTEQ,
		DataFlowLogicalEQ,
		DataFlowLogicalNEQ,
		StructuralLogicalNOT,
		StructuralLogicalAND,
		StructuralLogicalNAND,
		StructuralLogicalOR,
		StructuralLogicalLT,
		StructuralLogicalLTEQ,
		StructuralLogicalGT,
		StructuralLogicalGTEQ,
		StructuralLogicalEQ,
		StructuralLogicalNEQ
	} LogicalModule_t;

	`include "config/src/logical_config.svh"
	`include "sequence_items/src/logical_sequence_item.svh"
	`include "sequence/src/logical_sequence.svh"
	`include "sequencer/src/logical_sequencer.svh"
	`include "monitor/src/logical_monitor.svh"
	`include "driver/src/logical_driver.svh"
	`include "agent/src/logical_agent.svh"
	`include "score_board/src/logical_scoreboard.svh"
	`include "environment/src/logical_environment.svh"
	`include "test/src/logical_test.svh"
endpackage : logical_hvl_pkg
