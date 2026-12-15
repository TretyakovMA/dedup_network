`ifndef RX_DECODE_TEST
`define RX_DECODE_TEST
class rx_decode_test extends rx_base_test;
    `uvm_component_utils(rx_decode_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    virtual function void setup_rx_config();
        foreach (cfg.ch_cfg[i]) begin
            cfg.ch_cfg[i].tid_val = 8'ha0 + i;
            cfg.ch_cfg[i].sdr_clk_div = 3;
        end
    endfunction

    local task send_frame(int ch, frame_t kind, bit [12:0] sample = 0, bit bad_crc = 0);
        sdr_transaction tr = sdr_transaction::make_frame(kind, sample, 8'h35);
        tr.pack_with_crc();
        if (bad_crc)
            tr.data[$][0] ^= 1'b1;
        env.sdr_agent_h[ch].sequencer.execute_item(tr);
    endtask

    local task drive_channel(int ch);
        // Один и тот же ключ хранит разные измерения в разных каналах.
        send_frame(ch, FRAME_KEY);
        send_frame(ch, FRAME_SYNC, {ch[1:0], 11'h7ff});
        send_frame(ch, FRAME_RAW, 13'h0000);
        send_frame(ch, FRAME_KEY, 0, 1); // CRC-6 сохраняет словарь.
        send_frame(ch, FRAME_KEY);
        send_frame(ch, FRAME_SYNC, 13'h1234, 1); // CRC-8 инвалидирует словарь.
        send_frame(ch, FRAME_KEY);
        send_frame(ch, FRAME_REFRESH_SYNC, {ch[1:0], 11'h080});
        send_frame(ch, FRAME_KEY);
    endtask

    virtual task main_phase(uvm_phase phase);
        axis_ready_item stall = axis_ready_item::type_id::create("stall");
        super.main_phase(phase);
        phase.raise_objection(this);

        // Накопить несколько слов каждого канала до первого handshake.
        stall.ready = 0;
        stall.num_cycles = 1000;
        fork
            env.axis_agent_h.sequencer.execute_item(stall);
        join_none
        foreach (cfg.ch_cfg[i]) begin
            automatic int ch = i;
            fork
                drive_channel(ch);
            join_none
        end
        wait fork;
        phase.drop_objection(this);
    endtask

    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (env.scoreboard.matched_count != 5 * `NUM_CHANNELS)
            `uvm_error(get_name(), $sformatf("Expected %0d AXIS matches, got %0d",
                                            5 * `NUM_CHANNELS, env.scoreboard.matched_count))
    endfunction
endclass
`endif
