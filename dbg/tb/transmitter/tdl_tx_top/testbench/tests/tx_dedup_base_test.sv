`ifndef TX_DEDUP_BASE_TEST
`define TX_DEDUP_BASE_TEST
virtual class tx_dedup_base_test extends tx_base_test;
    localparam int unsigned WORDS_PER_BURST = 8;
    localparam int unsigned MIXED_BURSTS    = 3;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    pure virtual function policy_algo_t get_policy();

    virtual function void setup_tx_config();
        policy_algo_t selected_policy = get_policy();

        // Keep the dictionary below capacity and disable BF/aging to isolate
        // cold insertion and repeated-word lookup. CMS-CU remains enabled.
        if (!cfg.randomize() with {
            algo_sel             == local::selected_policy;
            bypass_en            == 1'b0;
            sdr_clk_div          == 16'd20;
            cu_disable           == 1'b0;
            aging_disable        == 1'b1;
            aging_period         == 16'd1024;
            bf_en                == 1'b0;
            slru_thresh          == 8'd64;
            hit_rate_thresh      == 8'h80;
            irq_fifo_overflow_en == 1'b0;
            irq_aging_event_en   == 1'b0;
            irq_high_hit_rate_en == 1'b0;
            irq_spi_addr_err_en  == 1'b0;
        })
            `uvm_fatal(get_name(), "Failed to randomize TX deduplication configuration")
    endfunction: setup_tx_config

    virtual task main_phase(uvm_phase phase);
        tx_axis_traffic_seq repeated_seq, mixed_seq;

        super.main_phase(phase);
        phase.raise_objection(this);

        // One pool word guarantees a miss followed by hits regardless of seed.
        repeated_seq = tx_axis_traffic_seq::type_id::create("repeated_seq");
        repeated_seq.words_per_burst = WORDS_PER_BURST;
        repeated_seq.num_bursts      = 1;
        repeated_seq.payloads_size   = 1;
        repeated_seq.payload_pick_pct = 100;
        repeated_seq.start(env.axis_agent_h.sequencer);

        mixed_seq = tx_axis_traffic_seq::type_id::create("mixed_seq");
        mixed_seq.words_per_burst = WORDS_PER_BURST;
        mixed_seq.num_bursts      = MIXED_BURSTS;
        mixed_seq.payloads_size   = 4;
        mixed_seq.payload_pick_pct = 75;
        mixed_seq.start(env.axis_agent_h.sequencer);
        phase.drop_objection(this);
    endtask: main_phase
endclass
`endif
