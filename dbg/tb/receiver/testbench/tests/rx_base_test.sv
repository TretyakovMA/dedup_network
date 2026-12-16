`ifndef RX_BASE_TEST
`define RX_BASE_TEST
class rx_base_test extends uvm_test;
    `uvm_component_utils(rx_base_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    rx_config            cfg;
    rx_env               env;
    custom_report_server my_server;
    start_clock_seq      start_clk_seq;
    reset_seq            rst_seq;
    rx_config_ch_seq     ch_cfg_seq[`NUM_CHANNELS];
    rx_config_global_seq global_cfg_seq;

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        my_server = new();
        uvm_report_server::set_server(my_server);

        cfg = rx_config::type_id::create("cfg");
        if (!uvm_config_db #(clock_uvc_config)::get(this, "", "clk_config", cfg.clk_cfg))
            `uvm_fatal(get_name(), "Failed to get clock config")
        if (!uvm_config_db #(reset_uvc_config)::get(this, "", "rst_config", cfg.rst_cfg))
            `uvm_fatal(get_name(), "Failed to get reset config")

        foreach (cfg.ch_cfg[i]) begin
            cfg.ch_cfg[i].clk_period = cfg.clk_cfg.get_period();
            cfg.ch_cfg[i].sdr_agent_cfg.clk_period = cfg.clk_cfg.get_period();
        end
        setup_rx_config();

        uvm_config_db #(rx_config)::set(null, "*", "rx_config", cfg);
        foreach (cfg.ch_cfg[i])
            uvm_config_db #(rx_ch_config)::set(null, "*", $sformatf("rx_ch_config_%0d", i), cfg.ch_cfg[i]);
        env = rx_env::type_id::create("env", this);
    endfunction: build_phase

    virtual function void setup_rx_config();
        if (!cfg.randomize())
            `uvm_fatal(get_name(), "Failed to randomize RX configuration")
    endfunction: setup_rx_config

    virtual function void start_of_simulation_phase(uvm_phase phase);
        super.start_of_simulation_phase(phase);
        uvm_top.print_topology();
    endfunction: start_of_simulation_phase

    task reset_phase(uvm_phase phase);
        phase.raise_objection(this);
        rst_seq = reset_seq::type_id::create("rst_seq");
        rst_seq.delay_time = 0;
        rst_seq.duration_time = cfg.get_clk_period() * 20;
        rst_seq.start(env.rst_agent.sequencer);

        env.global_reg_block.reset();
        foreach (env.channel_reg_block[i]) begin
            env.channel_predictor[i].reset();
            env.channel_reg_block[i].reset();
        end
        
        phase.drop_objection(this);
    endtask: reset_phase

    virtual task configure_phase(uvm_phase phase);
        super.configure_phase(phase);
        if (!cfg.apply_dut_config) return;

        phase.raise_objection(this);
        foreach (ch_cfg_seq[i]) begin
            ch_cfg_seq[i] = rx_config_ch_seq::type_id::create($sformatf("ch_cfg_seq[%0d]", i));
            ch_cfg_seq[i].num_channel = i;
            ch_cfg_seq[i].start(null);
        end

        // Разрешаем приём и MSI только после настройки всех каналов.
        global_cfg_seq = rx_config_global_seq::type_id::create("global_cfg_seq");
        global_cfg_seq.start(null);
        phase.drop_objection(this);
    endtask: configure_phase

    task run_phase(uvm_phase phase);
        start_clk_seq = start_clock_seq::type_id::create("start_clk_seq");
        start_clk_seq.start(env.clk_agent.sequencer);
    endtask: run_phase

    virtual task main_phase(uvm_phase phase);
        super.main_phase(phase);
        phase.phase_done.set_drain_time(this, cfg.get_max_sdr_clk_period());
    endtask: main_phase

    virtual function void report_phase(uvm_phase phase);
        uvm_report_server server = uvm_report_server::get_server();

        if(server.get_severity_count(UVM_ERROR) > 0 || server.get_severity_count(UVM_FATAL) > 0) begin
            `uvm_info({get_name(), " mark_red"}, { "\n",
                "* * * * * * * * * * * * * * * * * * * *\n",
                "* * * * * * * TEST FAILED * * * * * * *\n",
                "* * * * * * * * * * * * * * * * * * * *"
            }, UVM_NONE)
        end
        else begin
            `uvm_info({get_name(), " mark_green"}, { "\n",
                "* * * * * * * * * * * * * * * * * * * *\n",
                "* * * * * * * TEST PASSED * * * * * * *\n",
                "* * * * * * * * * * * * * * * * * * * *"
            }, UVM_NONE)
        end
    endfunction: report_phase

    virtual function void pre_abort();
        check_phase(null);
        report_phase(null);
    endfunction
endclass
`endif
