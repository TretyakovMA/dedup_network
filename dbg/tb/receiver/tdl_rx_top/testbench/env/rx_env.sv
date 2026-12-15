`ifndef RX_ENV
`define RX_ENV
class rx_env extends uvm_env;
    `uvm_component_utils(rx_env)

    localparam uvm_reg_addr_t CHANNEL_BASE   = 'h100;
    localparam uvm_reg_addr_t CHANNEL_STRIDE = 'h40;

    rx_config        cfg;
    clock_uvc_agent  clk_agent;
    reset_uvc_agent  rst_agent;
    axis_agent       axis_agent_h;
    iolink_agent     iolink_agent_h;
    sdr_agent        sdr_agent_h[`NUM_CHANNELS];
    rx_scoreboard    scoreboard;

    rx_global_regs   global_reg_block;
    iolink_adapter   global_adapter;
    iolink_predictor global_predictor;

    rx_channel_regs  channel_reg_block[`NUM_CHANNELS];
    iolink_adapter   channel_adapter[`NUM_CHANNELS];
    iolink_predictor channel_predictor[`NUM_CHANNELS];

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(rx_config)::get(this, "", "rx_config", cfg) || cfg == null)
            `uvm_fatal(get_name(), "Failed to get RX configuration")
        if (cfg.clk_cfg == null || cfg.rst_cfg == null)
            `uvm_fatal(get_name(), "Missing clock or reset configuration")
        if (`NUM_CHANNELS < 1 || `NUM_CHANNELS > 4)
            `uvm_fatal(get_name(), "NUM_CHANNELS must be in the range 1..4")

        clk_agent = clock_uvc_agent::type_id::create("clk_agent", this);
        rst_agent = reset_uvc_agent::type_id::create("rst_agent", this);
        clk_agent.cfg = cfg.clk_cfg;
        rst_agent.cfg = cfg.rst_cfg;

        uvm_config_db #(agent_config)::set(this, "axis_agent_h", "cfg", cfg.axis_agent_cfg);
        uvm_config_db #(agent_config)::set(this, "iolink_agent_h", "cfg", cfg.iolink_agent_cfg);
        axis_agent_h   = axis_agent::type_id::create("axis_agent_h", this);
        iolink_agent_h = iolink_agent::type_id::create("iolink_agent_h", this);
        scoreboard     = rx_scoreboard::type_id::create("scoreboard", this);

        global_adapter   = iolink_adapter::type_id::create("global_adapter");
        global_predictor = iolink_predictor::type_id::create("global_predictor", this);
        global_reg_block = new("global_reg_block");
        global_reg_block.build();
        global_reg_block.lock_model();
        uvm_config_db #(rx_global_regs)::set(null, "*", "global_reg_block", global_reg_block);

        foreach (sdr_agent_h[i])
            build_channel(i);
    endfunction

    local function void build_channel(int unsigned i);
        string agent_name = $sformatf("sdr_agent_h[%0d]", i);
        string block_name = $sformatf("channel_reg_block_%0d", i);
        uvm_config_db #(agent_config)::set(this, agent_name, "cfg", cfg.sdr_agent_cfg[i]);
        uvm_config_db #(rx_config)::set(this, {agent_name, ".driver"}, "cfg", cfg);
        sdr_agent_h[i] = sdr_agent::type_id::create(agent_name, this);

        channel_adapter[i]   = iolink_adapter::type_id::create($sformatf("channel_adapter[%0d]", i));
        channel_predictor[i] = iolink_predictor::type_id::create($sformatf("channel_predictor[%0d]", i), this);
        channel_reg_block[i] = new(block_name);
        channel_reg_block[i].build();
        channel_reg_block[i].default_map.set_base_addr(CHANNEL_BASE + CHANNEL_STRIDE * i);
        channel_reg_block[i].CH_TID_CFG.tid_val.set_reset(i);
        channel_reg_block[i].CH_MSI_VECTOR.msi_data_payload.set_reset(i);
        channel_reg_block[i].lock_model();
        uvm_config_db #(rx_channel_regs)::set(null, "*", block_name, channel_reg_block[i]);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        axis_agent_h.monitor.ap.connect(scoreboard.axis_ap);
        iolink_agent_h.monitor.rx_ap.connect(scoreboard.iolink_rx_ap);
        iolink_agent_h.monitor.tx_ap.connect(scoreboard.iolink_tx_ap);

        connect_model(global_reg_block, global_adapter, global_predictor);
        foreach (sdr_agent_h[i]) begin
            sdr_agent_h[i].monitor.ap.connect(scoreboard.sdr_ap);
            connect_model(channel_reg_block[i], channel_adapter[i], channel_predictor[i]);
        end
    endfunction

    function void connect_model(uvm_reg_block model, iolink_adapter adapter, iolink_predictor predictor);
        predictor.map = model.default_map;
        predictor.adapter = adapter;
        iolink_agent_h.monitor.rx_ap.connect(predictor.req_ap);
        iolink_agent_h.monitor.tx_ap.connect(predictor.bus_in);
        if (iolink_agent_h.get_is_active() == UVM_ACTIVE)
            model.default_map.set_sequencer(iolink_agent_h.sequencer, adapter);
    endfunction

    function void reset_models();
        global_predictor.reset();
        global_reg_block.reset();
        foreach (channel_reg_block[i]) begin
            channel_predictor[i].reset();
            channel_reg_block[i].reset();
        end
    endfunction
endclass
`endif
