`ifndef RX_TRAFFIC_TEST
`define RX_TRAFFIC_TEST
class rx_traffic_test extends rx_base_test;
    `uvm_component_utils(rx_traffic_test)

    rx_sdr_traffic_seq traffic_seq[`NUM_CHANNELS];

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    virtual function void setup_rx_config();
        foreach (cfg.ch_cfg[i])
            cfg.ch_cfg[i].sdr_speed = VERY_FAST;
        super.setup_rx_config();
    endfunction: setup_rx_config

    virtual task main_phase(uvm_phase phase);
        super.main_phase(phase);
        phase.raise_objection(this);

        foreach (traffic_seq[i]) begin
            automatic int ch = i;
            traffic_seq[ch] = rx_sdr_traffic_seq::type_id::create($sformatf("traffic_seq[%0d]", ch));
            traffic_seq[ch].num_channel = ch;
            void'($value$plusargs("NUM_TRANSACTIONS=%d", traffic_seq[ch].num_transactions));
            void'($value$plusargs("KEY_PROBABILITY_PCT=%d", traffic_seq[ch].key_probability_pct));
            fork
                traffic_seq[ch].start(env.sdr_agent_h[ch].sequencer);
            join_none
        end
        wait fork;

        //check_traffic();
        phase.drop_objection(this);
    endtask: main_phase

    /*protected task check_counter(uvm_reg rg, int unsigned expected);
        uvm_status_e status;
        uvm_reg_data_t actual;
        rg.read(status, actual);
        if (status != UVM_IS_OK || actual !== expected)
            `uvm_error(get_name(), $sformatf("%s expected %0d, got %0d (status %s)",
                                           rg.get_full_name(), expected, actual, status.name()))
    endtask

    protected task check_traffic();
        int unsigned total_decoded = 0;
        foreach (traffic_seq[i]) begin
            int unsigned dropped = traffic_seq[i].invalid_key_count;
            int unsigned decoded = traffic_seq[i].num_transactions - dropped;
            check_counter(env.channel_reg_block[i].CNT_CH_DECODED, decoded);
            check_counter(env.channel_reg_block[i].CNT_CH_DROPPED, dropped);
            check_counter(env.channel_reg_block[i].CNT_CH_INVALID_KEY, dropped);
            check_counter(env.channel_reg_block[i].CNT_CH_CRC_ERRORS, 0);
            total_decoded += decoded;
        end
        check_counter(env.global_reg_block.CNT_AXIS_OUT, total_decoded);
    endtask*/
endclass
`endif
