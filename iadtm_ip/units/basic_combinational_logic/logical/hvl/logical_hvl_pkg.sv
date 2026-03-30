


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


	`include "hvl/Config/src/logical_config.svh"
	`include "hvl/SequenceItems/src/logical_sequence_item.svh"
	`include "hvl/Sequence/src/logical_sequence.svh"
	`include "hvl/Sequencer/src/logical_sequencer.svh"
	`include "hvl/Monitor/src/logical_monitor.svh"
	`include "hvl/Driver/src/logical_driver.svh"
	`include "hvl/Agent/src/logical_agent.svh"
	`include "hvl/ScoreBoard/src/logical_scoreboard.svh"
    `include "hvl/Environment/src/logical_environment.svh"
	`include "hvl/Test/src/logical_test.svh"
endpackage : logical_hvl_pkg
