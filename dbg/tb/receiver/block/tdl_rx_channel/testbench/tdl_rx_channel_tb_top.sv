`timescale 1ns/1ns

module tdl_rx_channel_test #(
    parameter int DICT_SIZE = 5
) (
    output logic done
);

    import tdl_tx_pkg::*;

    typedef logic [31:0] word_t;
    localparam int FIFO_DEPTH = 8;
    localparam logic [7:0] LAST_KEY = 8'(DICT_SIZE - 1);
    localparam word_t A = 32'hA1_B2_C3_41;
    localparam word_t B = 32'h12_34_56_78;
    localparam word_t C = 32'h88_CC_33_FF;
    localparam word_t D = 32'h37_25_19_01;
    localparam word_t E = 32'h80_40_20_10;
    localparam word_t F = 32'hDE_AD_BE_EF;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic channel_en = 1'b0;
    logic sdr_clk;
    logic sdr_data;
    logic sdr_ready;

    logic tx_busy;
    logic desc_valid = 1'b0;
    logic desc_ready;
    frame_t desc_type = FRAME_RAW;
    logic [7:0] desc_key = '0;
    word_t desc_data = '0;

    word_t fifo_data;
    logic fifo_valid;
    logic fifo_pop;
    logic drain_fifo = 1'b0;
    logic pop_once = 1'b0;
    logic word_commit;
    logic rx_fifo_full;
    logic key_out_of_range;
    logic [1:0] ch_fsm_state;
    logic sync_active;
    logic key_oor_event;
    logic fifo_ovf_event;
    logic [6:0] occupied_entries_scaled;
    logic dict_full;
    word_t cnt_ch_decoded;
    word_t cnt_ch_desync;

    word_t expected_words[$];
    word_t fifo_model[$];
    int commits;
    int key_oor_events;
    int dict_reads;

    always #10 clk = ~clk;
    assign fifo_pop = (drain_fifo && fifo_valid) || pop_once;

    // TX использует весь диапазон ключей, чтобы подать в RX кадры с ключами вне диапазона RX.
    tdl_tx_serializer #(.DICT_SIZE(256)) source (
        .clk             (clk),
        .rst_n           (rst_n),
        .tx_en           (1'b1),
        .sdr_clk_div     (16'd0),
        .busy            (tx_busy),
        .frame_done      (),
        .frame_done_type (),
        .desc_valid      (desc_valid),
        .desc_ready      (desc_ready),
        .desc_type       (desc_type),
        .desc_key        (desc_key),
        .desc_data       (desc_data),
        .sdr_data        (sdr_data),
        .sdr_clk         (sdr_clk),
        .sdr_ready       (sdr_ready)
    );

    tdl_rx_channel #(.DICT_SIZE(DICT_SIZE), .RX_FIFO_DEPTH(FIFO_DEPTH)) dut (
        .clk                     (clk),
        .rst_n                   (rst_n),
        .channel_en              (channel_en),
        .sdr_clk                 (sdr_clk),
        .sdr_data                (sdr_data),
        .sdr_ready               (sdr_ready),
        .fifo_data               (fifo_data),
        .fifo_valid              (fifo_valid),
        .fifo_pop                (fifo_pop),
        .word_commit             (word_commit),
        .rx_fifo_full            (rx_fifo_full),
        .key_out_of_range        (key_out_of_range),
        .ch_fsm_state            (ch_fsm_state),
        .sync_active             (sync_active),
        .key_oor_event           (key_oor_event),
        .fifo_ovf_event          (fifo_ovf_event),
        .occupied_entries_scaled (occupied_entries_scaled),
        .dict_full               (dict_full),
        .cnt_ch_decoded          (cnt_ch_decoded),
        .cnt_ch_desync           (cnt_ch_desync)
    );

    always @(posedge clk) begin : scoreboard
        word_t expected_word;
        bit was_full;

        if (!rst_n) begin
            expected_words.delete();
            fifo_model.delete();
            commits        = 0;
            key_oor_events = 0;
            dict_reads     = 0;
        end
        else begin
            was_full = (fifo_model.size() == FIFO_DEPTH);
            if (fifo_valid && fifo_pop) begin
                expected_word = fifo_model.pop_front();
                if (fifo_data !== expected_word)
                    $fatal(1, "DICT_SIZE=%0d: popped %08h, expected %08h", DICT_SIZE, fifo_data, expected_word);
            end
            if (word_commit) begin
                if (was_full || !channel_en || (expected_words.size() == 0))
                    $fatal(1, "DICT_SIZE=%0d: unexpected commit, full=%b channel_en=%b",
                           DICT_SIZE, was_full, channel_en);
                expected_word = expected_words.pop_front();
                fifo_model.push_back(expected_word);
                commits++;
            end
            if (key_oor_event) key_oor_events++;
            if (dut.dict_rd_en) dict_reads++;

            #1;
            if (cnt_ch_decoded !== word_t'(commits) || fifo_ovf_event !== 1'b0)
                $fatal(1, "DICT_SIZE=%0d: incorrect decoded count or overflow event", DICT_SIZE);
            if (fifo_valid !== (fifo_model.size() != 0) || rx_fifo_full !== (fifo_model.size() == FIFO_DEPTH))
                $fatal(1, "DICT_SIZE=%0d: FIFO flags do not match occupancy %0d", DICT_SIZE, fifo_model.size());
            if (fifo_valid && (fifo_data !== fifo_model[0]))
                $fatal(1, "DICT_SIZE=%0d: FIFO head=%08h, expected %08h", DICT_SIZE, fifo_data, fifo_model[0]);
        end
    end

    task automatic reset_link;
        @(negedge clk);
        rst_n      = 1'b0;
        channel_en = 1'b0;
        drain_fifo = 1'b0;
        repeat (2) @(negedge clk);
        if ({sdr_ready, fifo_valid, rx_fifo_full, key_out_of_range, ch_fsm_state,
             sync_active, dict_full, occupied_entries_scaled, cnt_ch_decoded, cnt_ch_desync} !== '0)
            $fatal(1, "DICT_SIZE=%0d: reset did not clear channel state", DICT_SIZE);
        rst_n      = 1'b1;
        channel_en = 1'b1;
        drain_fifo = 1'b1;
    endtask

    task automatic send_frame(input frame_t kind, input logic [7:0] key,
                              input word_t value, input bit produces_word = 1'b1);
        @(negedge clk);
        if (produces_word) expected_words.push_back(value);
        desc_type  = kind;
        desc_key   = key;
        desc_data  = (kind == FRAME_KEY) ? '0 : value;
        desc_valid = 1'b1;
        do @(posedge clk); while (!desc_ready);
        @(negedge clk);
        desc_valid = 1'b0;
    endtask

    task automatic wait_drained;
        do @(negedge clk);
        while (tx_busy || (ch_fsm_state != 2'b00) || fifo_valid || (expected_words.size() != 0));
    endtask

    task automatic pop_word;
        pop_once = 1'b1;
        @(negedge clk);
        pop_once = 1'b0;
    endtask

    initial begin : run_tests
        int reads_before;
        int expected_desync;

        done = 1'b0;
        reset_link();

        send_frame(FRAME_SYNC, LAST_KEY, A);
        send_frame(FRAME_KEY,  LAST_KEY, A);
        send_frame(FRAME_RAW,  8'h00, B);
        // Запрет приёма между подъёмом SDR и выборкой 13-го бита RAW.
        repeat (13) @(posedge sdr_clk);
        @(negedge clk);
        channel_en = 1'b0;
        repeat (8) @(negedge clk);
        if ({sdr_clk, sdr_ready, ch_fsm_state, sync_active} !== {2'b00, 2'b01, 1'b1} || commits != 2)
            $fatal(1, "DICT_SIZE=%0d: partial frame did not survive channel pause", DICT_SIZE);
        channel_en = 1'b1;
        send_frame(FRAME_SYNC, LAST_KEY, C);
        send_frame(FRAME_KEY,  LAST_KEY, C);
        wait_drained();
        if (commits != 5 || dict_reads != 2 || sync_active !== 1'b1 || occupied_entries_scaled !== 7'd0)
            $fatal(1, "DICT_SIZE=%0d: unexpected state after first SYNC/KEY sequence", DICT_SIZE);

        drain_fifo = 1'b0;
        for (int i = 0; i < FIFO_DEPTH; i++) begin
            send_frame(FRAME_RAW, 8'h00, 32'hF000_0000 + word_t'(i));
        end
        wait (rx_fifo_full);

        // SYNC ждёт места и обновляет словарь на том же фронте, что и FIFO.
        send_frame(FRAME_SYNC, 8'h00, D);
        wait (!tx_busy);
        repeat (5) @(negedge clk);
        if ({sdr_ready, rx_fifo_full, ch_fsm_state} !== {2'b01, 2'b01} || occupied_entries_scaled !== 7'd0)
            $fatal(1, "DICT_SIZE=%0d: full FIFO did not hold SYNC", DICT_SIZE);
        pop_word();
        if (rx_fifo_full !== 1'b0 || occupied_entries_scaled !== 7'd0)
            $fatal(1, "DICT_SIZE=%0d: SYNC committed on the pop from a full FIFO", DICT_SIZE);
        @(negedge clk);
        if (rx_fifo_full !== 1'b1 || occupied_entries_scaled !== 7'd1)
            $fatal(1, "DICT_SIZE=%0d: SYNC did not commit after space became available", DICT_SIZE);

        // KEY читает строку один раз и удерживает ответ после выключения канала.
        reads_before = dict_reads;
        send_frame(FRAME_KEY, 8'h00, D);
        wait (dict_reads == reads_before + 1);
        @(negedge clk);
        channel_en = 1'b0;
        pop_word();
        repeat (8) @(negedge clk);
        if ({sdr_ready, rx_fifo_full, ch_fsm_state} !== {2'b00, 2'b01} || dict_reads != reads_before + 1)
            $fatal(1, "DICT_SIZE=%0d: channel did not preserve the pending KEY while disabled", DICT_SIZE);
        channel_en = 1'b1;
        drain_fifo = 1'b1;
        send_frame(FRAME_RAW,  8'h00, E);
        send_frame(FRAME_SYNC, 8'h00, F);
        send_frame(FRAME_KEY,  8'h00, F);
        wait_drained();
        if (commits != 10 + FIFO_DEPTH || dict_reads != reads_before + 2)
            $fatal(1, "DICT_SIZE=%0d: unexpected state after draining the full FIFO", DICT_SIZE);

        expected_desync = 0;
        if (DICT_SIZE < 256) begin
            reads_before = dict_reads;
            send_frame(FRAME_KEY, 8'(DICT_SIZE), '0, 1'b0);
            wait_drained();
            if (key_oor_events != 1 || cnt_ch_desync !== 32'd1 || {key_out_of_range, sync_active} !== 2'b10)
                $fatal(1, "DICT_SIZE=%0d: invalid KEY did not report one range error", DICT_SIZE);

            // Этот ключ совпадает со строкой 0 после сужения индекса.
            send_frame(FRAME_SYNC, 8'(1 << $clog2(DICT_SIZE)), B, 1'b0);
            wait_drained();
            if (key_oor_events != 2 || cnt_ch_desync !== 32'd2 || dict_reads != reads_before ||
                occupied_entries_scaled !== 7'd1)
                $fatal(1, "DICT_SIZE=%0d: invalid SYNC changed dictionary state", DICT_SIZE);
            send_frame(FRAME_KEY, 8'h00, F);
            wait_drained();
            if ({key_out_of_range, sync_active} !== 2'b00)
                $fatal(1, "DICT_SIZE=%0d: unexpected status after a valid KEY", DICT_SIZE);
            expected_desync = 2;
        end

        for (int i = 0; i < DICT_SIZE; i++) begin
            send_frame(FRAME_SYNC, 8'(i), 32'hA500_0000 + word_t'(i));
        end
        wait_drained();
        if ({dict_full, sync_active} !== 2'b11 || cnt_ch_desync !== word_t'(expected_desync) ||
            occupied_entries_scaled !== 7'((DICT_SIZE == 256) ? 127 : (DICT_SIZE / 2)))
            $fatal(1, "DICT_SIZE=%0d: incorrect status for a filled dictionary", DICT_SIZE);

        if (DICT_SIZE == 5) begin
            reset_link();
            send_frame(FRAME_SYNC, LAST_KEY, A);
            send_frame(FRAME_KEY, 8'h00, '0, 1'b0);
            wait_drained();
            if (commits != 1 || dict_reads != 1 || key_oor_events != 0 || cnt_ch_desync !== 32'd1 ||
                {key_out_of_range, sync_active} !== 2'b00)
                $fatal(1, "KEY for an empty row did not produce exactly one desynchronization event");
            send_frame(FRAME_SYNC, 8'h00, D);
            send_frame(FRAME_KEY, 8'h00, D);
            wait_drained();
            if (commits != 3 || sync_active !== 1'b1 || cnt_ch_desync !== 32'd1)
                $fatal(1, "SYNC did not restore reception after a KEY for an empty row");
        end

        done = 1'b1;
    end
endmodule

module tdl_rx_channel_tb_top;
    logic [2:0] done;

    tdl_rx_channel_test #(.DICT_SIZE(2))   test_2   (.done(done[0]));
    tdl_rx_channel_test #(.DICT_SIZE(5))   test_5   (.done(done[1]));
    tdl_rx_channel_test #(.DICT_SIZE(256)) test_256 (.done(done[2]));

    initial begin
        wait (&done);
        $display("All RX channel tests passed (DICT_SIZE=2, 5, 256).");
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "RX channel test timed out");
    end
endmodule
