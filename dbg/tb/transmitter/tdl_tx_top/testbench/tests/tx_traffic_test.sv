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

        cfg.i2c_en = 1'b1;
        cfg.i2c_poll_period = 0;
        if(!cfg.randomize() with {
            i2c_sensor_addrs.size() == 2;
            irq_fifo_overflow_en == 1'b0;
            irq_aging_event_en   == 1'b0;
            irq_high_hit_rate_en == 1'b0;
            irq_spi_addr_err_en  == 1'b0;
        }) begin
            `uvm_fatal(get_name(), "Failed to randomize TX configuration")
        end
    endfunction: setup_tx_config

    virtual task run_phase(uvm_phase phase);
        super.run_phase(phase);

        fork
            begin
                tx_i2c_rsp_seq rsp_seq = tx_i2c_rsp_seq::type_id::create("rsp_seq");
                rsp_seq.start(env.i2c_agent_h.sequencer);
            end
        join_none
    endtask: run_phase

    virtual task main_phase(uvm_phase phase);
        tx_sdr_traffic_seq traffic_seq;

        super.main_phase(phase);
        phase.raise_objection(this);

        traffic_seq = tx_sdr_traffic_seq::type_id::create("traffic_seq");
        traffic_seq.start(env.sdr_agent_h.sequencer);

        phase.drop_objection(this);
    endtask: main_phase
endclass
`endif
