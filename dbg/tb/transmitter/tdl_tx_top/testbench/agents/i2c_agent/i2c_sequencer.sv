`ifndef I2C_SEQUENCER
`define I2C_SEQUENCER
class i2c_sequencer extends uvm_sequencer #(i2c_transfer_item);
    `uvm_component_utils(i2c_sequencer)

    uvm_tlm_analysis_fifo #(i2c_transfer_item) tr_fifo;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        tr_fifo = new("tr_fifo", this);
    endfunction

endclass
`endif
