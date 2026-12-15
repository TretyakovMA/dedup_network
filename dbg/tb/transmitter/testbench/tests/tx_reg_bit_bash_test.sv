`ifndef TX_REG_BIT_BASH_TEST
`define TX_REG_BIT_BASH_TEST
class tx_reg_bit_bash_test extends tx_base_test;
    `uvm_component_utils(tx_reg_bit_bash_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    uvm_reg_bit_bash_seq bit_bash_seq;

    virtual function void setup_tx_config();
        cfg.apply_dut_config = 1'b0;
    endfunction: setup_tx_config

    task main_phase(uvm_phase phase);
        super.main_phase(phase);
        bit_bash_seq = uvm_reg_bit_bash_seq::type_id::create("bit_bash_seq");
        bit_bash_seq.model = env.reg_block;
        phase.raise_objection(this);
        bit_bash_seq.start(null);
        phase.drop_objection(this);
    endtask: main_phase
endclass
`endif