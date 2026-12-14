`timescale 1ns/1ns

module tdl_rx_channel_test #(
    parameter int DICT_SIZE = 5,
    parameter int FIFO_DEPTH = 8,
    parameter int TX_PHASE_NS = 3
) (
    output logic done
);

    import tdl_tx_pkg::*;

    typedef logic [31:0] word_t;
    typedef logic [SAMPLE_WIDTH-1:0] sample_t;
    localparam logic [7:0] LAST_KEY = 8'(DICT_SIZE - 1);
    localparam sample_t A = 13'h1341;
    localparam sample_t B = 13'h1678;
    localparam sample_t C = 13'h13FF;
    localparam sample_t D = 13'h1901;
    localparam sample_t E = 13'h0010;
    localparam sample_t F = 13'h1EEF;

    logic clk = 1'b0;
    logic tx_clk = 1'b0;
    logic rst_n = 1'b0;
    logic channel_en_next = 1'b0;
    logic ch_soft_reset = 1'b0, flush_ch_dict = 1'b0, clr_ch_counters = 1'b0;
    logic sdr_clk, tx_sdr_clk;
    logic manual_mode = 1'b0, manual_clk = 1'b0, manual_data = 1'b0;
    logic sdr_data;
    logic tx_sdr_data;
    logic sdr_ready;
    logic ready_meta, ready_sync;
    logic corrupt_bit = 1'b0;

    logic tx_busy;
    logic desc_valid = 1'b0;
    logic desc_ready;
    frame_t desc_type = FRAME_RAW;
    logic [7:0] desc_key = '0;
    logic [SAMPLE_WIDTH-1:0] desc_data = '0;

    sample_t fifo_data;
    logic fifo_valid;
    logic fifo_pop;
    logic drain_fifo = 1'b0;
    logic pop_once = 1'b0;
    logic word_commit;
    logic fifo_empty, fifo_full, bit_arrival;
    logic [6:0] fifo_level;
    logic crc_err_event, invalid_key_event, frame_lost_event;
    logic [1:0] ch_fsm_state;
    logic key_oor_event;
    logic [8:0] valid_entries;
    word_t cnt_ch_crc_errors, cnt_ch_invalid_key;
    word_t cnt_ch_decoded;
    word_t cnt_ch_dropped;

    sample_t expected_words[$];
    sample_t fifo_model[$];
    int commits;
    int key_oor_events;
    int dict_reads, lost_events, arrivals;
    word_t decoded, dropped, crc_errors, invalid_keys;

    always #10 clk = ~clk;
    initial begin
        #(TX_PHASE_NS);
        forever #10 tx_clk = ~tx_clk;
    end
    always_ff @(posedge tx_clk or negedge rst_n) begin
        if (!rst_n) begin
            ready_meta <= 1'b0;
            ready_sync <= 1'b0;
        end
        else begin
            ready_meta <= sdr_ready;
            ready_sync <= ready_meta;
        end
    end
    assign fifo_pop = (drain_fifo && fifo_valid) || pop_once;
    assign sdr_clk  = manual_mode ? manual_clk : tx_sdr_clk;
    assign sdr_data = manual_mode ? manual_data : (tx_sdr_data ^ corrupt_bit);

    // TX использует весь диапазон ключей, чтобы подать в RX кадры с ключами вне диапазона RX.
    tdl_tx_serializer #(.DICT_SIZE(256)) source (
        .clk             (tx_clk),
        .rst_n           (rst_n),
        .send_en         (1'b1),
        .clear           (1'b0),
        .sdr_clk_div     (16'd2),
        .busy            (tx_busy),
        .frame_done      (),
        .frame_done_type (),
        .desc_valid      (desc_valid),
        .desc_ready      (desc_ready),
        .desc_type       (desc_type),
        .desc_key        (desc_key),
        .desc_data       (desc_data),
        .sdr_data        (tx_sdr_data),
        .sdr_clk         (tx_sdr_clk),
        .sdr_ready       (ready_sync)
    );

    tdl_rx_channel #(
        .SAMPLE_WIDTH  (SAMPLE_WIDTH),
        .DICT_SIZE     (DICT_SIZE),
        .RX_FIFO_DEPTH (FIFO_DEPTH)
    ) dut (
        .clk, .rst_n, .channel_en_next,
        .ch_soft_reset, .flush_ch_dict, .clr_ch_counters,
        .sdr_clk, .sdr_data, .sdr_ready, .bit_arrival,
        .fifo_data, .fifo_valid, .fifo_pop, .word_commit,
        .fifo_empty, .fifo_full, .fifo_level, .ch_fsm_state, .valid_entries,
        .crc_err_event, .key_oor_event, .invalid_key_event, .frame_lost_event,
        .cnt_ch_decoded, .cnt_ch_dropped, .cnt_ch_crc_errors, .cnt_ch_invalid_key
    );

    always @(posedge clk) begin : scoreboard
        sample_t expected_word;
        bit was_full;

        if (!rst_n) begin
            expected_words.delete();
            fifo_model.delete();
            commits        = 0;
            key_oor_events = 0;
            dict_reads     = 0;
            lost_events    = 0;
            arrivals       = 0;
            decoded        = 0;
            dropped        = 0;
            crc_errors     = 0;
            invalid_keys   = 0;
        end
        else begin
            if (ch_soft_reset) begin
                if ({word_commit, fifo_valid, dut.dict_rd_en, dut.dict_wr_en, key_oor_event,
                     invalid_key_event, crc_err_event, frame_lost_event} !== '0)
                    $fatal(1, "%m transfer or event during soft reset");
                fifo_model.delete();
                expected_words.delete();
            end
            if (bit_arrival) arrivals++;
            if (frame_lost_event) lost_events++;
            if (clr_ch_counters) begin
                decoded = 0;
                dropped = 0;
                crc_errors = 0;
                invalid_keys = 0;
            end
            else begin
                if (word_commit) decoded++;
                if (key_oor_event || invalid_key_event || crc_err_event || frame_lost_event) dropped++;
                if (crc_err_event) crc_errors++;
                if (invalid_key_event) invalid_keys++;
            end
            was_full = (fifo_model.size() == FIFO_DEPTH);
            if (fifo_valid && fifo_pop) begin
                expected_word = fifo_model.pop_front();
                if (fifo_data !== expected_word)
                    $fatal(1, "DICT_SIZE=%0d: popped %08h, expected %08h", DICT_SIZE, fifo_data, expected_word);
            end
            if (word_commit) begin
                if ((was_full && !(fifo_valid && fifo_pop)) || (expected_words.size() == 0))
                    $fatal(1, "DICT_SIZE=%0d: unexpected commit, full=%b", DICT_SIZE, was_full);
                expected_word = expected_words.pop_front();
                if (dut.fifo_write_data !== expected_word)
                    $fatal(1, "%m committed %h instead of %h", dut.fifo_write_data, expected_word);
                fifo_model.push_back(expected_word);
                commits++;
            end
            if (key_oor_event) key_oor_events++;
            if (dut.dict_rd_en) dict_reads++;

            #1;
            if ({cnt_ch_decoded, cnt_ch_dropped, cnt_ch_crc_errors, cnt_ch_invalid_key} !==
                {decoded, dropped, crc_errors, invalid_keys})
                $fatal(1, "%m counters do not match accepted words and error pulses");
            if (fifo_empty !== (fifo_model.size() == 0) || fifo_level !== 7'(fifo_model.size()) ||
                fifo_valid !== (fifo_model.size() != 0) || fifo_full !== (fifo_model.size() == FIFO_DEPTH))
                $fatal(1, "%m FIFO flags or level do not match occupancy %0d", fifo_model.size());
            if (fifo_valid && (fifo_data !== fifo_model[0]))
                $fatal(1, "DICT_SIZE=%0d: FIFO head=%08h, expected %08h", DICT_SIZE, fifo_data, fifo_model[0]);
        end
    end

    task automatic reset_link;
        @(negedge clk);
        rst_n           = 1'b0;
        channel_en_next = 1'b0;
        drain_fifo      = 1'b0;
        repeat (2) @(negedge clk);
        if ({sdr_ready, fifo_valid, fifo_full, ch_fsm_state, valid_entries,
             cnt_ch_decoded, cnt_ch_dropped, cnt_ch_crc_errors, cnt_ch_invalid_key} !== '0)
            $fatal(1, "DICT_SIZE=%0d: reset did not clear channel state", DICT_SIZE);
        rst_n           = 1'b1;
        channel_en_next = 1'b1;
        drain_fifo      = 1'b1;
    endtask

    task automatic send_frame(input frame_t kind, input logic [7:0] key,
                              input sample_t value, input bit produces_word = 1'b1);
        @(negedge tx_clk);
        if (produces_word) expected_words.push_back(value);
        desc_type  = kind;
        desc_key   = key;
        desc_data  = (kind == FRAME_KEY) ? '0 : value;
        desc_valid = 1'b1;
        do @(posedge tx_clk); while (!desc_ready);
        @(negedge tx_clk);
        desc_valid = 1'b0;
    endtask

    task automatic wait_drained;
        do @(negedge clk);
        while (tx_busy || (ch_fsm_state != 2'b00) || fifo_valid || (expected_words.size() != 0));
    endtask

    task automatic pop_word;
        // Вызов возможен из домена TX. Запрос должен охватить один фронт RX.
        @(negedge clk);
        pop_once = 1'b1;
        @(negedge clk);
        pop_once = 1'b0;
    endtask

    // Независимый источник контрольных битов и повреждённых заголовков.
    // Держим данные по 40 нс до и после подъёма, между кадрами линия остановлена.
    task automatic drive_bits(input word_t bits, input int length);
        int prior_arrivals;
        prior_arrivals = arrivals;
        if (tx_busy || tx_sdr_clk) $fatal(1, "%m serializer still active");
        manual_mode = 1'b1;
        for (int i = length-1; i >= 0; i--) begin
            manual_data = bits[i];
            repeat (2) @(negedge clk);
            manual_clk = 1'b1;
            repeat (2) @(negedge clk);
            manual_clk = 1'b0;
        end
        manual_mode = 1'b0;
        repeat (6) @(negedge clk);
        if (arrivals != prior_arrivals + length)
            $fatal(1, "%m expected %0d synchronized bits, got %0d", length, arrivals - prior_arrivals);
    endtask

    task automatic soft_reset;
        ch_soft_reset = 1'b1;
        @(negedge clk);
        ch_soft_reset = 1'b0;
        if ({ch_fsm_state, valid_entries, fifo_level, fifo_valid} !== '0 || !fifo_empty)
            $fatal(1, "%m soft reset did not clear datapath");
    endtask

    task automatic check_commands;
        reset_link();
        drain_fifo = 1'b0;
        send_frame(FRAME_SYNC, 0, A);
        do @(negedge clk); while (!word_commit);
        clr_ch_counters = 1'b1;
        @(negedge clk);
        clr_ch_counters = 1'b0;
        if (cnt_ch_decoded !== 0 || valid_entries !== 1 || fifo_level !== 1)
            $fatal(1, "%m clear must win over increment without suppressing SYNC");

        send_frame(FRAME_KEY, 0, A);
        do @(negedge clk); while (tx_busy || ch_fsm_state != 0 || fifo_level != 2);
        channel_en_next = 1'b0;
        flush_ch_dict = 1'b1;
        @(negedge clk);
        flush_ch_dict = 1'b0;
        if (sdr_ready || valid_entries !== 0 || fifo_level !== 2 || cnt_ch_decoded !== 1)
            $fatal(1, "%m FLUSH modified FIFO or statistics");
        drain_fifo = 1'b1;
        wait_drained();
        channel_en_next = 1'b1;
        send_frame(FRAME_KEY, 0, '0, 0);
        wait_drained();
        if (cnt_ch_invalid_key !== 1 || cnt_ch_dropped !== 1)
            $fatal(1, "%m KEY survived FLUSH");

        // Сброс одновременно с ответом словаря и запросом извлечения из FIFO.
        drain_fifo = 1'b0;
        send_frame(FRAME_REFRESH_SYNC, 0, C);
        send_frame(FRAME_KEY, 0, C);
        do @(negedge clk); while (!dut.dict_rd_valid);
        if (!fifo_valid || !dut.dict_rd_entry_valid) $fatal(1, "%m missing KEY response");
        pop_once = 1'b1;
        soft_reset();
        pop_once = 1'b0;
        if (cnt_ch_decoded !== 2 || cnt_ch_dropped !== 1 || cnt_ch_invalid_key !== 1)
            $fatal(1, "%m soft reset changed statistics");
        drain_fifo = 1'b1;
        send_frame(FRAME_KEY, 0, '0, 0);
        send_frame(FRAME_RAW, 0, F);
        wait_drained();
        if (cnt_ch_decoded !== 3 || cnt_ch_invalid_key !== 2 || cnt_ch_dropped !== 2)
            $fatal(1, "%m canceled KEY leaked into next frame");

        drive_bits(32'h1, 2);
        if (ch_fsm_state !== 2'b01) $fatal(1, "%m partial frame not reported");
        clr_ch_counters = 1'b1;
        soft_reset();
        clr_ch_counters = 1'b0;
        if ({cnt_ch_decoded, cnt_ch_dropped, cnt_ch_crc_errors, cnt_ch_invalid_key} !== '0)
            $fatal(1, "%m combined clear and soft reset failed");
        send_frame(FRAME_RAW, 0, B);
        wait_drained();
        if (cnt_ch_decoded !== 1) $fatal(1, "%m partial frame survived reset");
    endtask

    task automatic check_errors;
        int reads_before;
        reset_link();
        send_frame(FRAME_SYNC, 0, A);
        send_frame(FRAME_REFRESH_SYNC, 0, B);
        wait_drained();
        reads_before = dict_reads;
        // Испорченный KEY(0) с сохранённой границей. Чтения словаря быть не должно.
        drive_bits(32'hC020, 16);
        if (cnt_ch_crc_errors !== 1 || cnt_ch_dropped !== 1 || ch_fsm_state !== 0 ||
            valid_entries !== 1 || dict_reads != reads_before)
            $fatal(1, "%m CRC-6 damaged the dictionary or reached KEY lookup");
        send_frame(FRAME_KEY, 0, B);
        wait_drained();
        if (DICT_SIZE < 256) begin
            send_frame(FRAME_REFRESH_SYNC, 8'hFF, A, 0);
            wait_drained();
            if (key_oor_events != 1 || valid_entries !== 1 || cnt_ch_dropped !== 2)
                $fatal(1, "%m REFRESH_SYNC out of range");
        end

        // Два события на одном кадре считаются одним отбрасыванием.
        drain_fifo = 1'b0;
        send_frame(FRAME_RAW, 0, D);
        do @(negedge clk); while (tx_busy || fifo_level != 1);
        drive_bits(32'hC000, 16);
        if (ch_fsm_state !== 2'b11 || sdr_ready || valid_entries !== 0 || lost_events != 1 ||
            cnt_ch_crc_errors !== 2 || cnt_ch_dropped !== (DICT_SIZE < 256 ? 3 : 2))
            $fatal(1, "%m incorrect CRC-6 plus FRAME_LOST handling");
        channel_en_next = 1'b0;
        drive_bits(32'hFF, 8);
        channel_en_next = 1'b1;
        repeat (3) @(negedge clk);
        if (sdr_ready || ch_fsm_state !== 2'b11 || lost_events != 1 || fifo_level !== 1 ||
            cnt_ch_crc_errors !== 2 || cnt_ch_dropped !== (DICT_SIZE < 256 ? 3 : 2))
            $fatal(1, "%m continued decoding after FRAME_LOST");
        pop_word();
        soft_reset();
        if (!sdr_ready || cnt_ch_crc_errors !== 2) $fatal(1, "%m recovery from FRAME_LOST");
        drive_bits(32'b10, 2);
        if (lost_events != 2 || cnt_ch_crc_errors !== 2 || sdr_ready)
            $fatal(1, "%m forbidden prefix was not rejected");
        soft_reset();
        drive_bits(32'b011, 3);
        if (lost_events != 3 || cnt_ch_crc_errors !== 2 || sdr_ready)
            $fatal(1, "%m invalid RAW header was not rejected");
        soft_reset();
        send_frame(FRAME_SYNC, 0, E);
        send_frame(FRAME_KEY, 0, E);
        drain_fifo = 1'b1;
        wait_drained();
        if (valid_entries !== 1 || cnt_ch_decoded !== 6) $fatal(1, "%m failed to restart");
    endtask

    task automatic check_full_exchange;
        // Стресс-тест тракта после декодера. Только здесь подаём целые кадры
        // вопреки sdr_ready=0, чтобы получить ожидающий дескриптор при полном FIFO.
        reset_link();
        drain_fifo = 1'b0;
        for (int i = 0; i < FIFO_DEPTH; i++)
            send_frame(FRAME_RAW, 0, sample_t'(i));
        do @(negedge clk); while (!fifo_full || tx_busy);
        expected_words.push_back(13'h10C8);
        drive_bits(32'h26B0_C852, 32);
        if (!dut.sample_valid || sdr_ready || valid_entries !== 0 || cnt_ch_decoded !== FIFO_DEPTH)
            $fatal(1, "%m SYNC changed dictionary before FIFO commit");
        pop_word();
        if (!fifo_full || sdr_ready || valid_entries !== 1 || cnt_ch_decoded !== FIFO_DEPTH + 1)
            $fatal(1, "%m SYNC not committed atomically with pop");

        expected_words.push_back(13'h10C8);
        drive_bits(32'hCD64, 16);
        repeat (5) @(negedge clk);
        if (!dut.sample_valid || dict_reads != 1 || ch_fsm_state !== 2'b01 ||
            cnt_ch_decoded !== FIFO_DEPTH + 1 || dut.fifo_write_data !== 13'h10C8)
            $fatal(1, "%m KEY not held or dictionary read repeated");
        pop_word();
        if (!fifo_full || sdr_ready || dict_reads != 1 || cnt_ch_decoded !== FIFO_DEPTH + 2)
            $fatal(1, "%m simultaneous KEY commit and FIFO pop failed");
        drain_fifo = 1'b1;
        wait_drained();
        if (!sdr_ready || cnt_ch_dropped !== 0) $fatal(1, "%m failed to resume after full FIFO");
    endtask


    initial begin : run_tests
        int reads_before;
        int expected_dropped;

        done = 1'b0;
        reset_link();

        send_frame(FRAME_SYNC, LAST_KEY, A);
        send_frame(FRAME_KEY,  LAST_KEY, A);
        send_frame(FRAME_RAW,  8'h00, B);
        // Запрет приёма между подъёмом SDR и выборкой 13-го бита RAW.
        repeat (13) @(posedge sdr_clk);
        @(negedge clk);
        channel_en_next = 1'b0;
        repeat (8) @(negedge clk);
        if ({sdr_clk, sdr_ready, ch_fsm_state} !== {2'b00, 2'b01} || commits != 2)
            $fatal(1, "DICT_SIZE=%0d: partial frame did not survive channel pause", DICT_SIZE);
        channel_en_next = 1'b1;
        send_frame(FRAME_SYNC, LAST_KEY, C);
        send_frame(FRAME_KEY,  LAST_KEY, C);
        wait_drained();
        if (commits != 5 || dict_reads != 2 || valid_entries !== 9'd1)
            $fatal(1, "DICT_SIZE=%0d: unexpected state after first SYNC/KEY sequence", DICT_SIZE);

        drain_fifo = 1'b0;
        for (int i = 0; i < FIFO_DEPTH; i++) begin
            send_frame(FRAME_RAW, 8'h00, 13'h1000 + sample_t'(i));
        end
        wait (fifo_full);

        // Полное FIFO останавливает передачу. Освобождение места возобновляет SYNC.
        send_frame(FRAME_SYNC, 8'h00, D);
        repeat (8) @(negedge clk);
        if (sdr_ready !== 1'b0 || sdr_clk !== 1'b0 || !tx_busy || valid_entries !== 9'd1)
            $fatal(1, "DICT_SIZE=%0d: full FIFO did not stop the next SYNC", DICT_SIZE);
        pop_word();
        wait (!tx_busy);
        repeat (5) @(negedge clk);
        if (fifo_full !== 1'b1 || valid_entries !== 9'd2)
            $fatal(1, "DICT_SIZE=%0d: resumed SYNC did not update FIFO and dictionary", DICT_SIZE);

        // Частично принятый KEY сохраняет позицию и CRC при отключении канала.
        reads_before = dict_reads;
        send_frame(FRAME_KEY, 8'h00, D);
        pop_word();
        repeat (5) @(posedge sdr_clk);
        @(negedge clk);
        channel_en_next = 1'b0;
        repeat (8) @(negedge clk);
        if ({sdr_ready, fifo_full, ch_fsm_state} !== {2'b00, 2'b01} || dict_reads != reads_before)
            $fatal(1, "DICT_SIZE=%0d: channel did not preserve the partial KEY while disabled", DICT_SIZE);
        channel_en_next = 1'b1;
        drain_fifo = 1'b1;
        send_frame(FRAME_RAW,  8'h00, E);
        send_frame(FRAME_SYNC, 8'h00, F);
        send_frame(FRAME_KEY,  8'h00, F);
        wait_drained();
        if (commits != 10 + FIFO_DEPTH || dict_reads != reads_before + 2)
            $fatal(1, "DICT_SIZE=%0d: unexpected state after draining the full FIFO", DICT_SIZE);

        expected_dropped = 0;
        if (DICT_SIZE < 256) begin
            reads_before = dict_reads;
            send_frame(FRAME_KEY, 8'(DICT_SIZE), '0, 1'b0);
            wait_drained();
            if (key_oor_events != 1 || cnt_ch_dropped !== 32'd1)
                $fatal(1, "DICT_SIZE=%0d: invalid KEY did not report one range error", DICT_SIZE);

            // Этот ключ совпадает со строкой 0 после сужения индекса.
            send_frame(FRAME_SYNC, 8'(1 << $clog2(DICT_SIZE)), B, 1'b0);
            wait_drained();
            if (key_oor_events != 2 || cnt_ch_dropped !== 32'd2 || dict_reads != reads_before ||
                valid_entries !== 9'd2)
                $fatal(1, "DICT_SIZE=%0d: invalid SYNC changed dictionary state", DICT_SIZE);
            send_frame(FRAME_KEY, 8'h00, F);
            wait_drained();
            if (cnt_ch_dropped !== 32'd2 || commits != 11 + FIFO_DEPTH)
                $fatal(1, "DICT_SIZE=%0d: unexpected status after a valid KEY", DICT_SIZE);
            expected_dropped = 2;
        end

        for (int i = 0; i < DICT_SIZE; i++) begin
            send_frame(FRAME_SYNC, 8'(i), 13'h1500 + sample_t'(i));
        end
        wait_drained();
        if (valid_entries !== 9'(DICT_SIZE) || cnt_ch_dropped !== word_t'(expected_dropped))
            $fatal(1, "DICT_SIZE=%0d: incorrect status for a filled dictionary", DICT_SIZE);

        if (DICT_SIZE == 5) begin
            reset_link();
            send_frame(FRAME_SYNC, LAST_KEY, A);
            send_frame(FRAME_KEY, 8'h00, '0, 1'b0);
            wait_drained();
            if (commits != 1 || dict_reads != 1 || key_oor_events != 0 || cnt_ch_dropped !== 32'd1 ||
                cnt_ch_invalid_key !== 32'd1)
                $fatal(1, "KEY for an empty row did not produce exactly one desynchronization event");
            send_frame(FRAME_SYNC, 8'h00, D);
            send_frame(FRAME_KEY, 8'h00, D);
            wait_drained();
            if (commits != 3 || valid_entries !== 9'd2 || cnt_ch_dropped !== 32'd1)
                $fatal(1, "SYNC did not restore reception after a KEY for an empty row");

            // Повреждаем младший бит CRC RAW на линии, затем восстанавливаем строку через REFRESH_SYNC.
            send_frame(FRAME_RAW, 8'h00, B, 1'b0);
            repeat (31) @(posedge sdr_clk);
            @(negedge sdr_clk);
            corrupt_bit = 1'b1;
            @(negedge sdr_clk);
            corrupt_bit = 1'b0;
            wait_drained();
            if (commits != 3 || valid_entries !== 9'd0 || cnt_ch_crc_errors !== 32'd1 ||
                cnt_ch_dropped !== 32'd2 || ch_fsm_state !== 2'b00)
                $fatal(1, "Bad RAW CRC did not invalidate the dictionary and preserve frame boundary");
            send_frame(FRAME_KEY, 8'h00, '0, 1'b0);
            wait_drained();
            if (commits != 3 || cnt_ch_dropped !== 32'd3)
                $fatal(1, "A KEY read a dictionary entry invalidated by CRC");
            send_frame(FRAME_REFRESH_SYNC, 8'h00, F);
            send_frame(FRAME_KEY, 8'h00, F);
            wait_drained();
            if (commits != 5 || valid_entries !== 9'd1 || cnt_ch_dropped !== 32'd3)
                $fatal(1, "REFRESH_SYNC did not restore an invalidated entry");
        end

        check_commands();
        check_errors();
        if (DICT_SIZE == 256) check_full_exchange();
        $display("RX channel PASS: DICT_SIZE=%0d FIFO_DEPTH=%0d TX_PHASE_NS=%0d", DICT_SIZE, FIFO_DEPTH, TX_PHASE_NS);
        done = 1'b1;
    end
endmodule

module tdl_rx_channel_tb_top;
    logic [2:0] done;

    tdl_rx_channel_test #(.DICT_SIZE(2),   .FIFO_DEPTH(8),  .TX_PHASE_NS(3))  test_2   (.done(done[0]));
    tdl_rx_channel_test #(.DICT_SIZE(5),   .FIFO_DEPTH(9),  .TX_PHASE_NS(11)) test_5   (.done(done[1]));
    tdl_rx_channel_test #(.DICT_SIZE(256), .FIFO_DEPTH(64), .TX_PHASE_NS(17)) test_256 (.done(done[2]));

    initial begin
        wait (&done);
        $display("All RX channel tests passed (DICT_SIZE=2, 5, 256).");
        $finish;
    end

    initial begin
        #3000000;
        $fatal(1, "RX channel test timed out, done=%b", done);
    end
endmodule
