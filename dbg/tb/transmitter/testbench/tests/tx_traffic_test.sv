`ifndef TX_TRAFFIC_TEST
`define TX_TRAFFIC_TEST
class tx_traffic_test extends tx_base_test;
    `uvm_component_utils(tx_traffic_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    virtual function void setup_tx_config();
        string algo;
        string sdr_speed;
        string aging_period_mode;
        string slru_thresh_mode;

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
        if ($value$plusargs("AGING_PERIOD=%s", aging_period_mode)) begin
            case (aging_period_mode.toupper())
                "OFF":        cfg.aging_period_mode = AGING_OFF;
                "VERY_SHORT": cfg.aging_period_mode = AGING_VERY_SHORT;
                "SHORT":      cfg.aging_period_mode = AGING_SHORT;
                "MEDIUM":     cfg.aging_period_mode = AGING_MEDIUM;
                "NORMAL":     cfg.aging_period_mode = AGING_NORMAL;
                "LONG":       cfg.aging_period_mode = AGING_LONG;
                default: `uvm_fatal(get_name(), $sformatf(
                    "Invalid +AGING_PERIOD=%s. Expected OFF, VERY_SHORT, SHORT, MEDIUM, NORMAL or LONG",
                    aging_period_mode))
            endcase
        end
        if ($value$plusargs("SLRU_THRESH=%s", slru_thresh_mode)) begin
            case (slru_thresh_mode.toupper())
                "TINY":     cfg.slru_thresh_mode = SLRU_TINY;
                "SMALL":    cfg.slru_thresh_mode = SLRU_SMALL;
                "NORMAL":   cfg.slru_thresh_mode = SLRU_NORMAL;
                "BALANCED": cfg.slru_thresh_mode = SLRU_BALANCED;
                "LARGE":    cfg.slru_thresh_mode = SLRU_LARGE;
                default: `uvm_fatal(get_name(), $sformatf(
                    "Invalid +SLRU_THRESH=%s. Expected TINY, SMALL, NORMAL, BALANCED or LARGE", slru_thresh_mode))
            endcase
        end
        if ($value$plusargs("SDR_SPEED=%s", sdr_speed)) begin
            case (sdr_speed.toupper())
                "VERY_SLOW": cfg.sdr_speed = VERY_SLOW;
                "SLOW":      cfg.sdr_speed = SLOW;
                "MEDIUM":    cfg.sdr_speed = MEDIUM;
                "FAST":      cfg.sdr_speed = FAST;
                "VERY_FAST": cfg.sdr_speed = VERY_FAST;
                default: `uvm_fatal(get_name(), $sformatf(
                    "Invalid +SDR_SPEED=%s. Expected VERY_SLOW, SLOW, MEDIUM, FAST or VERY_FAST", sdr_speed))
            endcase
        end
        if ($test$plusargs("I2C_FAST_DEBUG")) begin
            cfg.i2c_fast_debug = 1;
            cfg.sdr_speed      = FAST;
        end 

        cfg.i2c_en = 1'b1;
        if ($test$plusargs("REFRESH_EN")) begin
            cfg.refresh_en = 1;
            cfg.refresh_period = 2'b01; // P=8
        end
        cfg.enable_drive_nack                  = $test$plusargs("DRIVE_NACK");
        cfg.i2c_agent_cfg.enable_stretch_scl   = $test$plusargs("STRETCH_SCL");
        cfg.i2c_agent_cfg.enable_drive_timeout = $test$plusargs("DRIVE_TIMEOUT");
        if(!cfg.randomize() with {
            i2c_sensor_addrs.size() == 4;
            irq_fifo_overflow_en    == 0;
            irq_aging_event_en      == 0;
            irq_spi_addr_err_en     == 0;
            irq_i2c_nack_en         == 1;
        }) begin
            `uvm_fatal(get_name(), "Failed to randomize TX configuration")
        end
    endfunction: setup_tx_config

    virtual task run_phase(uvm_phase phase);
        super.run_phase(phase);

        fork
            begin
                tx_i2c_rsp_seq rsp_seq = tx_i2c_rsp_seq::type_id::create("rsp_seq");

                if (cfg.i2c_fast_debug) begin
                    if(cfg.i2c_poll_period != 0)
                        rsp_seq.temp_conversion_period = cfg.i2c_poll_period * 10ms;
                    else
                        rsp_seq.temp_conversion_period = 10ms;
                end

                if ($test$plusargs("REFRESH_EN"))
                    rsp_seq.temp_hold_probability_pct = 100;
                else if ($test$plusargs("TEMP_HOLD_HIGH"))
                    rsp_seq.temp_hold_probability_pct = $urandom_range(100, 90);
                else if ($test$plusargs("TEMP_HOLD_MEDIUM"))
                    rsp_seq.temp_hold_probability_pct = $urandom_range(80, 70);
                else if ($test$plusargs("TEMP_HOLD_LOW"))
                    rsp_seq.temp_hold_probability_pct = $urandom_range(60, 50);

                `uvm_info(get_name(), $sformatf("I2C temperature hold probability = %0d%%, conversion period = %0d ms",
                    rsp_seq.temp_hold_probability_pct, int'(rsp_seq.temp_conversion_period / 1ms)), UVM_LOW)
                rsp_seq.start(env.i2c_agent_h.sequencer);
            end
        join_none
    endtask: run_phase

    virtual task main_phase(uvm_phase phase);
        tx_sdr_traffic_seq traffic_seq;

        super.main_phase(phase);
        phase.raise_objection(this);

        traffic_seq = tx_sdr_traffic_seq::type_id::create("traffic_seq");
        if ($test$plusargs("REFRESH_EN"))
            traffic_seq.frame_count = 9 * cfg.i2c_sensor_addrs.size();
        traffic_seq.start(env.sdr_agent_h.sequencer);

        phase.drop_objection(this);
    endtask: main_phase
endclass
`endif
