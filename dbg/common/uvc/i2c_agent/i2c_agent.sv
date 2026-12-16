`ifndef I2C_AGENT
`define I2C_AGENT
class i2c_agent extends uvm_agent;
    `uvm_component_utils(i2c_agent)

    i2c_config    cfg;
    i2c_monitor   monitor;
    i2c_driver    driver;
    i2c_sequencer sequencer;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(i2c_config)::get(this, "", "cfg", cfg))
            `uvm_fatal(get_name(), "Failed to get I2C agent configuration")
        is_active = cfg.is_active;
        monitor = i2c_monitor::type_id::create("monitor", this);
        monitor.cfg = cfg;
        if (get_is_active() == UVM_ACTIVE) begin
            driver     = i2c_driver::type_id::create("driver", this);
            sequencer  = i2c_sequencer::type_id::create("sequencer", this);
            driver.cfg = cfg;
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            monitor.req_ap.connect(sequencer.tr_fifo.analysis_export);
            driver.seq_item_port.connect(sequencer.seq_item_export);
        end
    endfunction
endclass
`endif
