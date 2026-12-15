`ifndef RX_REG_HW_RESET_TEST
`define RX_REG_HW_RESET_TEST
class rx_reg_hw_reset_test extends rx_base_test;
    `uvm_component_utils(rx_reg_hw_reset_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    uvm_reg_hw_reset_seq global_reset_seq;
    uvm_reg_hw_reset_seq channel_reset_seq[`NUM_CHANNELS];

    virtual function void setup_rx_config();
        cfg.apply_dut_config = 1'b0;
    endfunction: setup_rx_config

    task main_phase(uvm_phase phase);
        super.main_phase(phase);
        phase.raise_objection(this);

        global_reset_seq = uvm_reg_hw_reset_seq::type_id::create("global_reset_seq");
        global_reset_seq.model = env.global_reg_block;
        global_reset_seq.start(null);

        foreach (env.channel_reg_block[i]) begin
            channel_reset_seq[i] = uvm_reg_hw_reset_seq::type_id::create($sformatf("channel_reset_seq[%0d]", i));
            channel_reset_seq[i].model = env.channel_reg_block[i];
            channel_reset_seq[i].start(null);
        end

        phase.drop_objection(this);
    endtask: main_phase
endclass
`endif
