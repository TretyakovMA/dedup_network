`ifndef TX_CONFIG_SEQ
`define TX_CONFIG_SEQ
class tx_config_seq extends tx_base_seq;
    `uvm_object_utils(tx_config_seq)

    function new(string name = "tx_config_seq");
        super.new(name);
    endfunction: new

    protected task write_reg(uvm_reg rg, uvm_reg_data_t value);
        rg.write(status, value);
        if (status != UVM_IS_OK) begin
            `uvm_fatal(get_name(), $sformatf("Write to %s failed with status %s", 
                                            rg.get_full_name(), status.name()))
        end
    endtask: write_reg

    task body();
        write_reg(reg_block.MODE_REG,            cfg.get_mode_reg_value());
        write_reg(reg_block.AGING_PERIOD_LO,     cfg.aging_period[7:0]);
        write_reg(reg_block.AGING_PERIOD_HI,     cfg.aging_period[15:8]);
        write_reg(reg_block.BF_CTRL_REG,         cfg.get_bf_ctrl_reg_value());
        write_reg(reg_block.SLRU_CFG_REG,        cfg.slru_thresh);
        write_reg(reg_block.HIT_RATE_THRESH_REG, cfg.hit_rate_thresh);
        write_reg(reg_block.SDR_CLK_DIV_LO,      cfg.sdr_clk_div[7:0]);
        write_reg(reg_block.SDR_CLK_DIV_HI,      cfg.sdr_clk_div[15:8]);
        write_reg(reg_block.INT_ENABLE_REG,      cfg.get_int_enable_reg_value());

        // TX_EN takes effect after all other settings have been written.
        write_reg(reg_block.CTRL_REG,            cfg.get_ctrl_reg_value());

        `uvm_info({get_name(), " mark_purple"}, {"Applied ", cfg.convert2string()}, UVM_LOW)
    endtask: body
endclass
`endif
