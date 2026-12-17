`ifndef SYS_ENV
`define SYS_ENV
class sys_env extends uvm_env;
    `uvm_component_utils(sys_env)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    localparam uvm_reg_addr_t CHANNEL_BASE   = 'h100;
    localparam uvm_reg_addr_t CHANNEL_STRIDE = 'h40;

    sys_config                 cfg;
    clock_uvc_agent            clk_agent;
    reset_uvc_agent            rst_agent;
    axis_agent                 axis_agent_h;
    iolink_agent               iolink_agent_h;
    i2c_agent                  i2c_agent_h[`NUM_CHANNELS];
    spi_agent #(`NUM_CHANNELS) spi_agent_h;
    sys_scoreboard             scoreboard;

    rx_global_regs             global_reg_block;
    iolink_adapter             global_adapter;
    iolink_predictor           global_predictor;

    rx_channel_regs            channel_reg_block[`NUM_CHANNELS];
    iolink_adapter             channel_adapter[`NUM_CHANNELS];
    iolink_predictor           channel_predictor[`NUM_CHANNELS];

    typedef uvm_reg_predictor #(spi_transaction) spi_predictor;
    tx_regs                    tx_reg_block[`NUM_CHANNELS];
    spi_adapter                tx_adapter[`NUM_CHANNELS];
    spi_predictor              tx_predictor[`NUM_CHANNELS];

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(sys_config)::get(this, "", "sys_config", cfg) || cfg == null)
            `uvm_fatal(get_name(), "Failed to get SYS configuration")
        if (cfg.clk_cfg == null || cfg.rst_cfg == null)
            `uvm_fatal(get_name(), "Missing clock or reset configuration")
        if (`NUM_CHANNELS < 1 || `NUM_CHANNELS > 4)
            `uvm_fatal(get_name(), "NUM_CHANNELS must be in the range 1..4")

        clk_agent = clock_uvc_agent::type_id::create("clk_agent", this);
        rst_agent = reset_uvc_agent::type_id::create("rst_agent", this);
        clk_agent.cfg = cfg.clk_cfg;
        rst_agent.cfg = cfg.rst_cfg;

        uvm_config_db #(axis_config)::set(this, "axis_agent_h", "cfg", cfg.axis_agent_cfg);
        uvm_config_db #(iolink_config)::set(this, "iolink_agent_h", "cfg", cfg.iolink_agent_cfg);
        uvm_config_db #(spi_config)::set(this, "spi_agent_h",  "spi_config", cfg.spi_agent_cfg);
        axis_agent_h   = axis_agent::type_id::create("axis_agent_h", this);
        iolink_agent_h = iolink_agent::type_id::create("iolink_agent_h", this);
        spi_agent_h    = spi_agent #(`NUM_CHANNELS)::type_id::create("spi_agent_h", this);
        scoreboard     = sys_scoreboard::type_id::create("scoreboard", this);

        global_adapter   = iolink_adapter::type_id::create("global_adapter");
        global_predictor = iolink_predictor::type_id::create("global_predictor", this);
        global_reg_block = new("global_reg_block");
        global_reg_block.build();
        global_reg_block.lock_model();
        uvm_config_db #(rx_global_regs)::set(null, "*", "global_reg_block", global_reg_block);

        foreach (i2c_agent_h[i])
            build_channel(i);
    endfunction

    function void build_channel(int unsigned i);
        string agent_name = $sformatf("i2c_agent_h[%0d]", i);
        string block_name = $sformatf("channel_reg_block_%0d", i);
        uvm_config_db #(i2c_config)::set(this, agent_name, "cfg", cfg.i2c_agent_cfg);
        i2c_agent_h[i] = i2c_agent::type_id::create(agent_name, this);

        tx_adapter[i] = spi_adapter::type_id::create($sformatf("tx_adapter[%0d]", i));
        tx_adapter[i].slave_id = i;
        tx_predictor[i] = spi_predictor::type_id::create($sformatf("tx_predictor[%0d]", i), this);
        tx_reg_block[i] = new($sformatf("tx_reg_block_%0d", i));
        tx_reg_block[i].build();
        tx_reg_block[i].lock_model();
        uvm_config_db #(tx_regs)::set(null, "*", $sformatf("tx_reg_block_%0d", i), tx_reg_block[i]);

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
        if (cfg.axis_agent_cfg.is_active == UVM_ACTIVE)
            axis_agent_h.monitor.ap.connect(axis_agent_h.sequencer.tr_fifo.analysis_export);

        connect_model(global_reg_block, global_adapter, global_predictor);
        foreach (i2c_agent_h[i]) begin
            i2c_agent_h[i].monitor.ap.connect(scoreboard.ref_model.ch_model[i].i2c_ap);

            tx_predictor[i].map = tx_reg_block[i].default_map;
            tx_predictor[i].adapter = tx_adapter[i];
            spi_agent_h.write_monitor.slave_ap[i].connect(tx_predictor[i].bus_in);
            spi_agent_h.read_monitor.slave_ap[i].connect(tx_predictor[i].bus_in);
            if (spi_agent_h.get_is_active() == UVM_ACTIVE)
                tx_reg_block[i].default_map.set_sequencer(spi_agent_h.sequencer, tx_adapter[i]);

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
endclass
`endif
