`ifndef SYS_AXIS_TRAFFIC_SEQ
`define SYS_AXIS_TRAFFIC_SEQ
class sys_axis_traffic_seq extends sys_base_seq;
    `uvm_object_utils(sys_axis_traffic_seq)
    `uvm_declare_p_sequencer(axis_sequencer)

    function new(string name = "sys_axis_traffic_seq");
        super.new(name);
    endfunction

    task set_poll_enable(bit enable);
        foreach (tx_reg_block[i])
            write_reg(tx_reg_block[i].I2C_CTRL_REG, {6'b0, enable, 1'b1});
    endtask

    // Снимки счётчиков между обходами. Статистика TX продолжает накапливаться.
    task report_scan_stage(int unsigned rounds, ref uvm_reg_data_t previous[`NUM_CHANNELS]);
        string stage, summary;
        uvm_reg_data_t keys;
        int unsigned training_end = cfg.training_end();
        int unsigned cycle_len = 64 + cfg.hot_rounds();
        if (rounds == 128)
            stage = "initial scan";
        else if (rounds == training_end && cfg.mode == SCAN_RESISTANCE)
            stage = "hot set training";
        else if (cfg.mode != SCAN_RESISTANCE && rounds > 128 && rounds <= training_end &&
                 (rounds - 128) % cfg.hot_rounds() == 0)
            stage = $sformatf("hot set training %0d", (rounds - 128) / cfg.hot_rounds());
        else if (rounds > training_end && (rounds - training_end) % cycle_len == 64)
            stage = $sformatf("scan %0d", 1 + (rounds - training_end) / cycle_len);
        else if (rounds > training_end && (rounds - training_end) % cycle_len == 0)
            stage = $sformatf("hot set revisit %0d", (rounds - training_end) / cycle_len);
        else
            return;

        foreach (tx_reg_block[i]) begin
            read_reg(tx_reg_block[i].CNT_KEY_FRAMES, keys);
            summary = {summary, $sformatf(" %s=%0d", cfg.algo_sel[i].name(), keys - previous[i])};
            previous[i] = keys;
        end
        `uvm_info("SYS_SCAN", $sformatf("Round %0d, %s, KEY in stage%s", rounds, stage, summary), UVM_NONE)
    endtask

    task run_polls(int unsigned count, bit trace_scan = 0);
        axis_transaction tr;
        int unsigned per_round = cfg.samples_per_round();
        uvm_reg_data_t previous[`NUM_CHANNELS] = '{default:0};
        set_poll_enable(1);
        for (int unsigned n = 0; n < count; n++) begin
            fork
                p_sequencer.tr_fifo.get(tr);
                begin
                    #(cfg.axis_timeout);
                    `uvm_fatal("AXIS_TIMEOUT", $sformatf("No AXIS transaction within %0t after %0d of %0d",
                        cfg.axis_timeout, n, count))
                end
            join_any
            disable fork;
            if (trace_scan && (n + 1) % per_round == 0)
                report_scan_stage((n + 1) / per_round, previous);
        end
        `uvm_info(get_name(), $sformatf("Received %0d AXIS transactions, stopping polling", count), UVM_LOW)
        set_poll_enable(0);
        foreach (tx_reg_block[i])
            wait_for_idle(tx_reg_block[i]);
    endtask

    task fill_dictionaries();
        uvm_reg_data_t ch_status;
        int unsigned count = cfg.fill_rounds() * cfg.samples_per_round();
        `uvm_info("SYS_FILL", $sformatf("Filling dictionaries with %0d AXIS transactions", count), UVM_NONE)
        run_polls(count);

        // Очистить только статистику, сохранив словари и состояние политик.
        foreach (tx_reg_block[i]) begin
            read_reg(channel_reg_block[i].CH_STATUS, ch_status);
            `uvm_info("SYS_FILL", $sformatf("RX[%0d] %s VALID_ENTRIES=%0d/%0d",
                i, cfg.algo_sel[i].name(), ch_status[24:16], SYS_DICT_SIZE), UVM_NONE)
            write_reg(tx_reg_block[i].CMD_REG, 8'h02);
        end
        write_reg(global_reg_block.RX_GLOBAL_CMD, 32'h02);
        p_sequencer.tr_fifo.flush();
    endtask

    task get_channel_stats(int i, output string report);
        tx_regs tx = tx_reg_block[i];
        rx_channel_regs rx = channel_reg_block[i];
        uvm_reg_data_t tx_status, irq_status, i2c_status, sensor_err;
        uvm_reg_data_t words, keys, raw, syncs, refresh, filtered;
        uvm_reg_data_t ch_status, ch_irq, decoded, dropped, crc_errors, invalid_keys;
        longint unsigned frames, bits_sent;
        real hit_rate, key_rate, savings;

        read_reg(tx.STATUS_REG, tx_status);
        read_reg(tx.INT_STATUS_REG, irq_status);
        read_reg(tx.I2C_STATUS_REG, i2c_status);
        read_reg(tx.I2C_SENSOR_ERR_REG, sensor_err);
        read_reg(tx.CNT_TOTAL_WORDS, words);
        read_reg(tx.CNT_KEY_FRAMES, keys);
        read_reg(tx.CNT_RAW_FRAMES, raw);
        read_reg(tx.CNT_SYNC_FRAMES, syncs);
        read_reg(tx.CNT_REFRESH_FRAMES, refresh);
        read_reg(tx.CNT_BF_FILTERED, filtered);

        read_reg(rx.CH_STATUS, ch_status);
        read_reg(rx.CH_INT_STATUS, ch_irq);
        read_reg(rx.CNT_CH_DECODED, decoded);
        read_reg(rx.CNT_CH_DROPPED, dropped);
        read_reg(rx.CNT_CH_CRC_ERRORS, crc_errors);
        read_reg(rx.CNT_CH_INVALID_KEY, invalid_keys);

        // REFRESH_SYNC — попадание в словарь, но передаётся длинным кадром.
        frames = keys + raw + syncs + refresh;
        bits_sent = FRAME_SHORT_W * keys + FRAME_LONG_W * (raw + syncs + refresh);
        if (frames != 0) begin
            hit_rate = 100.0 * (keys + refresh) / frames;
            key_rate = 100.0 * keys / frames;
            savings = 100.0 * (1.0 - real'(bits_sent) / (FRAME_LONG_W * frames));
        end
        report = $sformatf({
            "\nTX[%0d] %s STATUS=0x%02h INT_STATUS=0x%02h I2C_STATUS=0x%02h SENSOR_ERR=0x%02h",
            "\n  TOTAL_WORDS=%0d KEY=%0d RAW=%0d SYNC=%0d REFRESH_SYNC=%0d BF_FILTERED=%0d",
            "\n  SDR=%0d bits HitRate=%.2f%% KeyRate=%.2f%% Savings=%.2f%%",
            "\n  RX[%0d] STATUS=0x%08h INT_STATUS=0x%08h VALID_ENTRIES=%0d DECODED=%0d DROPPED=%0d CRC_ERRORS=%0d INVALID_KEY=%0d"},
            i, cfg.algo_sel[i].name(), tx_status[7:0], irq_status[7:0], i2c_status[7:0], sensor_err[7:0],
            words, keys, raw, syncs, refresh, filtered, bits_sent, hit_rate, key_rate, savings,
            i, ch_status[31:0], ch_irq[31:0], ch_status[24:16], decoded, dropped, crc_errors, invalid_keys);
    endtask

    task body();
        uvm_reg_data_t rx_status, axis_out;
        string report, channel_report;

        `uvm_info(get_name(), $sformatf("Mode=%s sensor_seed=%0d slots=%0d fast_debug=%0b poll=%0d ms AXIS target=%0d",
            cfg.mode.name(), cfg.sensor_seed, cfg.i2c_agent_cfg.i2c_sensor_addrs.size(),
            cfg.i2c_fast_debug, cfg.i2c_poll_period * 10, cfg.axis_count), UVM_NONE)
        if (cfg.fill_dict)
            fill_dictionaries();
        run_polls(cfg.axis_count, cfg.mode inside {SCAN_RESISTANCE, DELAYED_REUSE, DELAYED_REUSE_RANDOM});
        foreach (tx_reg_block[i])
            write_reg(tx_reg_block[i].CTRL_REG, cfg.get_ctrl_reg_value(0));

        foreach (tx_reg_block[i]) begin
            get_channel_stats(i, channel_report);
            report = {report, channel_report};
        end
        read_reg(global_reg_block.RX_GLOBAL_STATUS, rx_status);
        read_reg(global_reg_block.CNT_AXIS_OUT, axis_out);
        `uvm_info("SYS_STATS", {$sformatf("RX_GLOBAL_STATUS=0x%08h CNT_AXIS_OUT=%0d", rx_status[31:0], axis_out),
                                report}, UVM_NONE)
    endtask
endclass
`endif
