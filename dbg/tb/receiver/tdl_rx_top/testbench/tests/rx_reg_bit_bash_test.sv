`ifndef RX_REG_BIT_BASH_TEST
`define RX_REG_BIT_BASH_TEST
class rx_reg_bit_bash_test extends rx_base_test;
    `uvm_component_utils(rx_reg_bit_bash_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    uvm_reg_bit_bash_seq global_bit_bash_seq;
    uvm_reg_bit_bash_seq channel_bit_bash_seq[`NUM_CHANNELS];

    virtual function void setup_rx_config();
        cfg.apply_dut_config = 1'b0;
    endfunction: setup_rx_config

    task main_phase(uvm_phase phase);
        super.main_phase(phase);
        phase.raise_objection(this);

        global_bit_bash_seq = uvm_reg_bit_bash_seq::type_id::create("global_bit_bash_seq");
        global_bit_bash_seq.model = env.global_reg_block;
        global_bit_bash_seq.start(null);

        foreach (env.channel_reg_block[i]) begin
            channel_bit_bash_seq[i] = uvm_reg_bit_bash_seq::type_id::create($sformatf("channel_bit_bash_seq[%0d]", i));
            channel_bit_bash_seq[i].model = env.channel_reg_block[i];
            channel_bit_bash_seq[i].start(null);
        end

        phase.drop_objection(this);
    endtask: main_phase
endclass
`endif
