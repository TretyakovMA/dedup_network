`ifndef AXIS_SEQUENCER
`define AXIS_SEQUENCER
class axis_sequencer extends uvm_sequencer #(axis_ready_item);
    `uvm_component_utils(axis_sequencer)

    uvm_tlm_analysis_fifo #(axis_transaction) tr_fifo;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        tr_fifo = new("tr_fifo", this);
    endfunction
endclass
`endif
