`ifndef TX_TRAFFIC_TEST
`define TX_TRAFFIC_TEST
class tx_traffic_test extends tx_base_test;
    `uvm_component_utils(tx_traffic_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    virtual function void setup_tx_config();
        string algo;

        if ($value$plusargs("ALGO=%s", algo)) begin
            case (algo.toupper())
                "TINYLFU": cfg.algo_sel = POLICY_TINYLFU;
                "SLRU":    cfg.algo_sel = POLICY_SLRU;
                "CLOCK":   cfg.algo_sel = POLICY_CLOCK;
                "LFU":     cfg.algo_sel = POLICY_LFU;
                default: `uvm_fatal(get_name(), $sformatf(
                    "Invalid +ALGO=%s. Expected TINYLFU, SLRU, CLOCK or LFU", algo))
            endcase
        end
        if($test$plusargs("BYPASS_EN")) begin
            cfg.bypass_en = 1;
        end
        if($test$plusargs("BF_EN")) begin
            cfg.bf_en = 1;
        end
        if($test$plusargs("CU_DISABLE")) begin
            cfg.cu_disable = 1;
        end
        if($test$plusargs("AGING_DISABLE")) begin
            cfg.aging_disable = 1;
        end
        if(!$value$plusargs("AGING_PERIOD=%0d", cfg.aging_period)) begin
            cfg.aging_period = 16'h0400;
        end
        if(!$value$plusargs("SLRU_THRESH=%0d", cfg.slru_thresh)) begin
            cfg.slru_thresh = 8'h40;
        end
        if(!$value$plusargs("SDR_CLK_DIV=%0d", cfg.sdr_clk_div)) begin
            cfg.sdr_clk_div = 16'd20;
        end
        if(!$value$plusargs("HIT_RATE_THRESH=%0d", cfg.hit_rate_thresh)) begin
            cfg.hit_rate_thresh = 8'h80;
        end

        if (cfg.algo_sel == POLICY_SLRU && !(int'(cfg.slru_thresh) inside {[1:TX_DICT_SIZE-1]}))
            `uvm_fatal(get_name(), $sformatf(
                "Invalid +SLRU_THRESH=%0d for SLRU. Expected 1..%0d", cfg.slru_thresh, TX_DICT_SIZE-1))

        if(!cfg.randomize() with {
            //irq_fifo_overflow_en == 1'b0;
            irq_aging_event_en   == 1'b0;
            irq_high_hit_rate_en == 1'b0;
            irq_spi_addr_err_en  == 1'b0;
        }) begin
            `uvm_fatal(get_name(), "Failed to randomize TX configuration")
        end
    endfunction: setup_tx_config

    virtual task main_phase(uvm_phase phase);
        tx_axis_traffic_seq main_seq;
        bit dense_traffic;

        super.main_phase(phase);
        phase.raise_objection(this);

        main_seq = tx_axis_traffic_seq::type_id::create("main_seq");
        dense_traffic = $test$plusargs("DENSE_TRAFFIC");

        if (dense_traffic) begin
            main_seq.words_per_burst = $urandom_range(5 * TX_INPUT_FIFO_DEPTH, 3 * TX_INPUT_FIFO_DEPTH);
        end
        if($test$plusargs("LONG_TRAFFIC")) begin
            main_seq.num_bursts = $urandom_range(40, 24);
        end
        if($test$plusargs("LARGE_PAYLOAD_POOL")) begin
            main_seq.payload_pick_pct = $urandom_range(100, 70);
        end
        if($test$plusargs("SMALL_PAYLOAD_POOL")) begin
            main_seq.payload_pick_pct = $urandom_range(30, 0);
        end
        if($test$plusargs("LARGE_PAYLOAD_SIZE")) begin
            main_seq.payloads_size = $urandom_range(3 * TX_DICT_SIZE, TX_DICT_SIZE);
        end
        if($test$plusargs("SMALL_PAYLOAD_SIZE")) begin
            main_seq.payloads_size = $urandom_range(TX_DICT_SIZE / 2 + 1, 1);
        end
        if($test$plusargs("NO_WAIT_IDLE_BETWEEN_BURSTS")) begin
            main_seq.wait_idle_between_bursts = 0;
        end
        

        main_seq.inter_word_gap_clk_cycles  = dense_traffic ? 0 : $urandom_range(6, 2);
        main_seq.inter_burst_gap_sdr_cycles = dense_traffic ? 0 : $urandom_range(250, 150);
        
        

        `uvm_info(get_name(), $sformatf(
            {"AXI traffic words_per_burst=%0d num_bursts=%0d payloads_size=%0d payload_pick_pct=%0d",
             " inter_word_gap_clk_cycles=%0d inter_burst_gap_sdr_cycles=%0d wait_idle_between_bursts=%0b"
            },
            main_seq.words_per_burst, main_seq.num_bursts, main_seq.payloads_size, main_seq.payload_pick_pct,
            main_seq.inter_word_gap_clk_cycles, main_seq.inter_burst_gap_sdr_cycles, main_seq.wait_idle_between_bursts), UVM_LOW)

        main_seq.start(env.axis_agent_h.sequencer);

        phase.drop_objection(this);
    endtask: main_phase
endclass
`endif
