`ifndef SDR_AGENT
`define SDR_AGENT
class sdr_agent extends uvm_agent;
    `uvm_component_utils(sdr_agent)

    function new(string name = "sdr_agent", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    typedef uvm_sequencer #(sdr_transaction) sdr_sequencer;

    sdr_sequencer sequencer;
    sdr_monitor   monitor;
    sdr_driver    driver;

    int unsigned  num_channel;
    sdr_config    cfg;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        if (num_channel >= `NUM_CHANNELS)
            `uvm_fatal(get_full_name(), $sformatf("Invalid SDR channel number %0d", num_channel))
        if (!uvm_config_db #(sdr_config)::get(this, "", "cfg", cfg) || cfg == null)
            `uvm_fatal(get_name(), "Failed to get agent configuration")

        is_active = cfg.is_active;
        if (get_is_active() == UVM_ACTIVE) begin
            sequencer  = sdr_sequencer::type_id::create("sequencer", this);
            driver     = sdr_driver::type_id::create("driver", this);
            driver.cfg = cfg;
            driver.num_channel = num_channel;
        end
        monitor = sdr_monitor::type_id::create("monitor", this);
        monitor.num_channel = num_channel;
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            driver.seq_item_port.connect(sequencer.seq_item_export);
        end
    endfunction
endclass
`endif
