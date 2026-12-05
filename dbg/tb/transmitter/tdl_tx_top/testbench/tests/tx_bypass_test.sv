`ifndef TX_BYPASS_TEST
`define TX_BYPASS_TEST
class tx_bypass_test extends tx_base_test;
    `uvm_component_utils(tx_bypass_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    virtual function void setup_tx_config();
        if (!cfg.randomize() with {
            bypass_en            == 1'b1;
            sdr_clk_div          == 16'd20;
            irq_fifo_overflow_en == 1'b0;
            irq_aging_event_en   == 1'b0;
            irq_high_hit_rate_en == 1'b0;
            irq_spi_addr_err_en  == 1'b0;
        }) begin
            `uvm_fatal(get_name(), "Failed to randomize TX bypass configuration")
        end
    endfunction: setup_tx_config

    virtual task main_phase(uvm_phase phase);
        tx_axis_traffic_seq seq;

        super.main_phase(phase);
        seq = tx_axis_traffic_seq::type_id::create("seq");
        phase.raise_objection(this);
        seq.start(env.axis_agent_h.sequencer);
        phase.drop_objection(this);
    endtask: main_phase
endclass
`endif
