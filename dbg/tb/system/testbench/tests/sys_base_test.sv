`ifndef SYS_BASE_TEST
`define SYS_BASE_TEST
class sys_base_test extends uvm_test;
    `uvm_component_utils(sys_base_test)

    sys_config cfg;
    sys_env env;
    sys_i2c_rsp_seq sensors[`NUM_CHANNELS];

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        custom_report_server server = new();
        super.build_phase(phase);
        uvm_report_server::set_server(server);
        cfg = sys_config::type_id::create("cfg");
        if (!uvm_config_db #(clock_uvc_config)::get(this, "", "clk_config", cfg.clk_cfg))
            `uvm_fatal(get_name(), "Missing clock configuration")
        if (!uvm_config_db #(reset_uvc_config)::get(this, "", "rst_config", cfg.rst_cfg))
            `uvm_fatal(get_name(), "Missing reset configuration")

        cfg.spi_agent_cfg.clk_period = cfg.clk_cfg.get_period();
        cfg.spi_agent_cfg.prer = 8;
        cfg.i2c_agent_cfg.clk_period = cfg.clk_cfg.get_period();
        setup_sys_config();
        if (cfg.i2c_fast_debug)
            cfg.i2c_poll_period = 1;
        // При длинных периодах между обходами не должен срабатывать тайм-аут AXIS.
        if (cfg.axis_timeout < cfg.i2c_poll_period * 10ms + 50ms)
            cfg.axis_timeout = cfg.i2c_poll_period * 10ms + 50ms;
        cfg.validate();
        uvm_config_db #(sys_config)::set(null, "*", "sys_config", cfg);
        env = sys_env::type_id::create("env", this);
    endfunction

    virtual function void setup_sys_config();
        string mode_name;
        int poll_period;
        int rounds = 1;
        if ($value$plusargs("MODE=%s", mode_name)) begin
            mode_name = mode_name.toupper();
            cfg.mode = cfg.mode.first();
            repeat (cfg.mode.num()) begin
                if (cfg.mode.name() == mode_name) break;
                cfg.mode = cfg.mode.next();
            end
            if (cfg.mode.name() != mode_name)
                `uvm_fatal(get_name(), {"Unknown +MODE=", mode_name})
        end
        cfg.i2c_fast_debug = $test$plusargs("I2C_FAST_DEBUG");
        if ($value$plusargs("I2C_POLL_PERIOD=%d", poll_period)) begin
            if (!(poll_period inside {[0:255]}))
                `uvm_fatal(get_name(), "Expected +I2C_POLL_PERIOD=0..255")
            cfg.i2c_poll_period = poll_period;
        end
        cfg.fill_dict = $test$plusargs("FILL_DICT");
        if (!$value$plusargs("AXIS_COUNT=%d", cfg.axis_count)) begin
            void'($value$plusargs("POLL_ROUNDS=%d", rounds));
            if (rounds <= 0 || longint'(rounds) * cfg.samples_per_round() > 32'h7fff_ffff)
                `uvm_fatal(get_name(), "Invalid +POLL_ROUNDS for the configured AXIS count")
            cfg.axis_count = rounds * cfg.samples_per_round();
        end
        void'($value$plusargs("SENSOR_SEED=%d", cfg.sensor_seed));
        void'($value$plusargs("WORKSET_SIZE=%d", cfg.workset_size));
        void'($value$plusargs("ZIPF_ALPHA=%f", cfg.zipf_alpha));
        void'($value$plusargs("HOLD_PCT=%d", cfg.temp_hold_probability_pct));
        void'($value$plusargs("HOT_PCT=%d", cfg.hot_probability_pct));
        void'($value$plusargs("SPIKE_PCT=%d", cfg.spike_probability_pct));
        void'($value$plusargs("SPIKE_LENGTH=%d", cfg.spike_length));
        void'($value$plusargs("PHASE_LENGTH=%d", cfg.phase_length));
    endfunction

    task run_phase(uvm_phase phase);
        start_clock_seq clk_seq = start_clock_seq::type_id::create("clk_seq");
        clk_seq.start(env.clk_agent.sequencer);
        foreach (sensors[i]) begin
            automatic int id = i;
            sensors[i] = sys_i2c_rsp_seq::type_id::create($sformatf("sensor_%0d", i));
            sensors[i].mode = cfg.mode;
            fork
                sensors[id].start(env.i2c_agent_h[id].sequencer);
            join_none
        end
        wait fork;
    endtask

    task reset_phase(uvm_phase phase);
        reset_seq rst_seq = reset_seq::type_id::create("rst_seq");
        phase.raise_objection(this);
        rst_seq.delay_time = 0;
        rst_seq.duration_time = 20 * cfg.clk_cfg.get_period();
        rst_seq.start(env.rst_agent.sequencer);
        env.global_reg_block.reset();
        env.global_predictor.reset();
        foreach (sensors[i]) begin
            env.tx_reg_block[i].reset();
            env.channel_reg_block[i].reset();
            env.channel_predictor[i].reset();
        end
        phase.drop_objection(this);
    endtask

    task configure_phase(uvm_phase phase);
        sys_config_seq config_seq = sys_config_seq::type_id::create("config_seq");
        phase.raise_objection(this);
        config_seq.start(null);
        phase.drop_objection(this);
    endtask

    task main_phase(uvm_phase phase);
        sys_axis_traffic_seq traffic_seq = sys_axis_traffic_seq::type_id::create("traffic_seq");
        phase.raise_objection(this);
        traffic_seq.start(env.axis_agent_h.sequencer);
        phase.drop_objection(this);
    endtask

    function void report_phase(uvm_phase phase);
        uvm_report_server server = uvm_report_server::get_server();
        if (server.get_severity_count(UVM_ERROR) || server.get_severity_count(UVM_FATAL))
            `uvm_info("sys_base_test mark_red", "TEST FAILED", UVM_NONE)
        else
            `uvm_info("sys_base_test mark_green", "TEST PASSED", UVM_NONE)
    endfunction
endclass
`endif
