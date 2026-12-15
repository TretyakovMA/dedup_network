`ifndef RX_CONFIG_CH_SEQ
`define RX_CONFIG_CH_SEQ
class rx_config_ch_seq extends rx_base_seq;
    `uvm_object_utils(rx_config_ch_seq)

    function new(string name = "rx_config_ch_seq");
        super.new(name);
    endfunction: new

    task body();
        write_reg(channel_reg_block.CH_TID_CFG,    ch_cfg.tid_val);
        write_reg(channel_reg_block.CH_MSI_VECTOR, ch_cfg.msi_data_payload);
        write_reg(channel_reg_block.CH_INT_ENABLE, ch_cfg.get_ch_int_enable_value());

        `uvm_info({get_name(), " mark_purple"}, $sformatf(
            "Applied RX channel %0d configuration: TID=0x%02h MSI_VECTOR=0x%08h INT_ENABLE=0x%0h",
            num_channel, ch_cfg.tid_val, ch_cfg.msi_data_payload, ch_cfg.get_ch_int_enable_value()), UVM_LOW)
    endtask: body
endclass
`endif
