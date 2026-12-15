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

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        my_server = new();
        uvm_report_server::set_server(my_server);

        cfg = rx_config::type_id::create("cfg");
        if (!uvm_config_db #(clock_uvc_config)::get(this, "", "clk_config", cfg.clk_cfg))
            `uvm_fatal(get_name(), "Failed to get clock config")
        if (!uvm_config_db #(reset_uvc_config)::get(this, "", "rst_config", cfg.rst_cfg))
            `uvm_fatal(get_name(), "Failed to get reset config")

        setup_rx_config();
        uvm_config_db #(rx_config)::set(null, "*", "rx_config", cfg);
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
        env.reset_models();
        rst_seq.start(env.rst_agent.sequencer);
        @(posedge cfg.clk_cfg.vif.clk iff cfg.rst_cfg.vif.rst != cfg.rst_cfg.active_level);
        phase.drop_objection(this);
    endtask: reset_phase

    task run_phase(uvm_phase phase);
        start_clk_seq = start_clock_seq::type_id::create("start_clk_seq");
        start_clk_seq.start(env.clk_agent.sequencer);
    endtask: run_phase

    virtual task main_phase(uvm_phase phase);
        super.main_phase(phase);
        phase.phase_done.set_drain_time(this, cfg.get_sdr_clk_period());
    endtask: main_phase

    virtual function void report_phase(uvm_phase phase);
        uvm_report_server server = uvm_report_server::get_server();
        if (server.get_severity_count(UVM_ERROR) > 0 || server.get_severity_count(UVM_FATAL) > 0) begin
            `uvm_info({get_name(), " mark_red"}, "TEST FAILED", UVM_NONE)
        end
        else begin
            `uvm_info({get_name(), " mark_green"}, "TEST PASSED", UVM_NONE)
        end
    endfunction: report_phase

    virtual function void pre_abort();
        check_phase(null);
        report_phase(null);
    endfunction
endclass
`endif
