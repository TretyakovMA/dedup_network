`ifndef SYS_CH_REF_MODEL
`define SYS_CH_REF_MODEL
class sys_ch_ref_model extends uvm_component;
    `uvm_component_utils(sys_ch_ref_model)

    int unsigned num_channel;
    uvm_analysis_imp #(i2c_transaction, sys_ch_ref_model) i2c_ap;
    uvm_analysis_port #(axis_transaction) exp_axis_ap;

    bit [1:0] slot_by_addr[bit [6:0]];
    bit [7:0] tid;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        sys_config cfg;
        super.build_phase(phase);
        i2c_ap = new("i2c_ap", this);
        exp_axis_ap = new("exp_axis_ap", this);
        if (!uvm_config_db #(sys_config)::get(this, "", "sys_config", cfg) || cfg == null)
            `uvm_fatal(get_name(), "Missing sys_config")

        tid = cfg.tid_base + num_channel;
        foreach (cfg.i2c_agent_cfg.i2c_sensor_addrs[slot])
            slot_by_addr[cfg.i2c_agent_cfg.i2c_sensor_addrs[slot]] = slot;
    endfunction

    function void write(i2c_transaction tr);
        axis_transaction exp;
        // Запись указателя регистра и неподтверждённое чтение не дают измерения.
        if (tr.op != I2C_RD || tr.ack != ACK)
            return;
        if (!slot_by_addr.exists(tr.addr_sensor)) begin
            `uvm_error(get_full_name(), $sformatf("Unknown I2C sensor address 0x%02h", tr.addr_sensor))
            return;
        end
        if (tr.data.size() != 2) begin
            `uvm_error(get_full_name(), $sformatf("Expected 2 LM75AD bytes, got %0d", tr.data.size()))
            return;
        end

        // LM75AD передаёт 11 бит кода температуры старшим байтом вперёд.
        exp = axis_transaction::type_id::create("expected_axis");
        exp.tid = tid;
        exp.data = {19'b0, slot_by_addr[tr.addr_sensor], tr.data[0], tr.data[1][7:5]};
        exp_axis_ap.write(exp);
    endfunction
endclass
`endif
