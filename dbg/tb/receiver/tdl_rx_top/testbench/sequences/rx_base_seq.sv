`ifndef RX_BASE_SEQ
`define RX_BASE_SEQ
class rx_base_seq extends uvm_sequence;
    `uvm_object_utils(rx_base_seq)

    function new(string name = "rx_base_seq");
        super.new(name);
    endfunction: new

    int             num_channel;
    rx_global_regs  global_reg_block;
    rx_channel_regs channel_reg_block;
    uvm_status_e    status;
    uvm_reg_data_t  value;
    rx_config       cfg;
    rx_ch_config    ch_cfg;

    task pre_body();
        if(!uvm_config_db #(rx_global_regs)::get(null, "*", "global_reg_block", global_reg_block)) begin
            `uvm_fatal(get_name(), "Failed to get global_reg_block from uvm_config_db")
        end
        if(!uvm_config_db #(rx_config)::get(null, "*", "rx_config", cfg)) begin
            `uvm_fatal(get_name(), "Failed to get rx_config from uvm_config_db")
        end
        if (!uvm_config_db #(rx_ch_config)::get(null, "*", $sformatf("rx_ch_config_%0d", num_channel), ch_cfg) || ch_cfg == null)
            `uvm_fatal(get_name(), $sformatf("Failed to get rx_ch_config_%0d from uvm_config_db", num_channel))
        if(!uvm_config_db #(rx_channel_regs)::get(null, "*", $sformatf("channel_reg_block_%0d", num_channel), channel_reg_block)) begin
            `uvm_fatal(get_name(), $sformatf("Failed to get channel_reg_block_%0d from uvm_config_db", num_channel))
        end
    endtask

    task write_reg(uvm_reg rg, uvm_reg_data_t data);
        rg.write(status, data);
        if (status != UVM_IS_OK)
            `uvm_fatal(get_name(), $sformatf("Write to %s failed with status %s",
                                            rg.get_full_name(), status.name()))
    endtask: write_reg
endclass
`endif
