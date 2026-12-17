`ifndef SYS_CONFIG_SEQ
`define SYS_CONFIG_SEQ
class sys_config_seq extends sys_base_seq;
    `uvm_object_utils(sys_config_seq)

    function new(string name = "sys_config_seq");
        super.new(name);
    endfunction

    task configure_tx(int i);
        tx_regs tx = tx_reg_block[i];
        i2c_config bus = cfg.i2c_agent_cfg;
        uvm_reg addr_regs[4] = '{tx.I2C_SENSOR_ADDR0, tx.I2C_SENSOR_ADDR1,
                                 tx.I2C_SENSOR_ADDR2, tx.I2C_SENSOR_ADDR3};
        bit [3:0] sensor_mask;

        write_reg(tx.MODE_REG, cfg.get_mode_reg_value(i));
        write_reg(tx.AGING_PERIOD_LO, cfg.aging_period[7:0]);
        write_reg(tx.AGING_PERIOD_HI, cfg.aging_period[15:8]);
        write_reg(tx.SLRU_CFG_REG, cfg.slru_thresh);
        write_reg(tx.SDR_CLK_DIV_LO, cfg.sdr_clk_div[7:0]);
        write_reg(tx.SDR_CLK_DIV_HI, cfg.sdr_clk_div[15:8]);
        write_reg(tx.INT_ENABLE_REG, cfg.int_enable);
        write_reg(tx.I2C_CLK_DIV_LO, bus.i2c_clk_div[7:0]);
        write_reg(tx.I2C_CLK_DIV_HI, bus.i2c_clk_div[15:8]);
        write_reg(tx.I2C_TIMEOUT_REG, bus.i2c_timeout);
        write_reg(tx.I2C_POLL_PERIOD_REG, cfg.i2c_poll_period);
        foreach (bus.i2c_sensor_addrs[slot]) begin
            write_reg(addr_regs[slot], bus.i2c_sensor_addrs[slot]);
            sensor_mask[slot] = 1;
        end
        write_reg(tx.I2C_SENSOR_EN, sensor_mask);
        // Опрос начнётся только после настройки всех TX.
        write_reg(tx.I2C_CTRL_REG, 8'h01);
        write_reg(tx.CTRL_REG, cfg.get_ctrl_reg_value(1));
        `uvm_info(get_name(), $sformatf("TX[%0d] %s TID=0x%02h sensors=%p poll=%0d ms",
            i, cfg.algo_sel[i].name(), cfg.tid_base + i, bus.i2c_sensor_addrs,
            cfg.i2c_poll_period * 10), UVM_LOW)
    endtask

    task body();
        bit [`NUM_CHANNELS-1:0] mask = '1;
        foreach (channel_reg_block[i])
            write_reg(channel_reg_block[i].CH_TID_CFG, cfg.tid_base + i);
        write_reg(global_reg_block.RX_ACTIVE_CH_MASK, mask);
        write_reg(global_reg_block.RX_GLOBAL_CTRL, 1);
        foreach (tx_reg_block[i])
            configure_tx(i);
    endtask
endclass
`endif
