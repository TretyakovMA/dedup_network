`ifndef TX_REG_HW_RESET_TEST
`define TX_REG_HW_RESET_TEST
class tx_reg_hw_reset_test extends tx_base_test;
    `uvm_component_utils(tx_reg_hw_reset_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    uvm_reg_hw_reset_seq reset_seq;

    virtual function void setup_tx_config();
        cfg.apply_dut_config = 1'b0;
    endfunction: setup_tx_config

    task main_phase(uvm_phase phase);
        super.main_phase(phase);
        reset_seq = uvm_reg_hw_reset_seq::type_id::create("reset_seq");
        reset_seq.model = env.reg_block;
        phase.raise_objection(this);
        reset_seq.start(null);
        phase.drop_objection(this);
    endtask: main_phase
endclass
`endif
