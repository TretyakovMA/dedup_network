`ifndef RX_CONFIG_GLOBAL_SEQ
`define RX_CONFIG_GLOBAL_SEQ
class rx_config_global_seq extends rx_base_seq;
    `uvm_object_utils(rx_config_global_seq)

    function new(string name = "rx_config_global_seq");
        super.new(name);
    endfunction: new

    task body();
        write_reg(global_reg_block.RX_MSI_ADDR,       cfg.msi_target_addr);
        write_reg(global_reg_block.RX_ACTIVE_CH_MASK, cfg.ch_enable_mask);
        write_reg(global_reg_block.RX_GLOBAL_CTRL,    cfg.get_global_ctrl_value());

        `uvm_info({get_name(), " mark_purple"}, $sformatf(
            "Applied RX global configuration: RX_EN=%b MSI_EN=%b CH_ENABLE_MASK=%b MSI_ADDR=0x%08h",
            cfg.rx_en, cfg.msi_en, cfg.ch_enable_mask, cfg.msi_target_addr), UVM_LOW)
    endtask: body
endclass
`endif
