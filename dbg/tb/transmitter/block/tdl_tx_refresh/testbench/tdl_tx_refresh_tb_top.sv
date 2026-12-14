module tdl_tx_refresh_test #(
    parameter int DICT_SIZE = 256
) (
    output bit done
);
    timeunit 1ns;
    timeprecision 1ps;

    import tdl_tx_pkg::*;
    typedef logic [$clog2(DICT_SIZE)-1:0] key_t;
    localparam key_t LAST = key_t'(DICT_SIZE-1);
    bit clk, rst_n, clear, refresh_en, hit, commit;
    key_t hit_key, commit_key;
    logic [1:0] refresh_period;
    logic refresh_due;
    frame_t commit_type;
    int unsigned counts [0:DICT_SIZE-1];
    int checked_cycles, refreshes;

    tdl_tx_refresh #(.DICT_SIZE(DICT_SIZE)) dut (.*);
    always #10ns clk = !clk;

    function automatic int unsigned period(input logic [1:0] code);
        case (code)
            0: return 16;
            1: return 8;
            2: return 32;
            3: return 64;
        endcase
    endfunction

    // Модель считает номер следующего попадания в целых числах без усечения до 6 бит.
    function automatic bit due();
        if (!rst_n || clear || !hit || !refresh_en || int'(hit_key) >= DICT_SIZE)
            return 0;
        return counts[hit_key] + 1 >= period(refresh_period);
    endfunction

    task automatic check_due();
        if (refresh_due !== due())
            $fatal(1, "N=%0d t=%t hit=%b key=%0d en=%b period=%0d due=%b expected=%b",
                   DICT_SIZE, $time, hit, hit_key, refresh_en, period(refresh_period), refresh_due, due());
    endtask

    task automatic check_rows();
        foreach (counts[k])
            if (32'(dut.refresh_cnt[k]) !== counts[k])
                $fatal(1, "N=%0d t=%t row=%0d count=%0d expected=%0d",
                       DICT_SIZE, $time, k, dut.refresh_cnt[k], counts[k]);
    endtask

    task automatic reset_dut();
        @(negedge clk);
        rst_n = 0;
        clear = 0;
        hit = 1;
        refresh_en = 1;
        refresh_period = 1;
        hit_key = LAST;
        commit = 1;
        commit_type = FRAME_KEY;
        commit_key = LAST;
        foreach (counts[k]) counts[k] = 0;
        #1ns;
        check_due();
        check_rows();
        @(posedge clk);
        #1ns;
        check_rows();
        commit = 0;
        hit = 0;
        rst_n = 1;
    endtask

    task automatic cycle(
        input bit is_hit, input key_t lookup, input bit enable, input logic [1:0] code,
        input bit accepted, input frame_t kind, input key_t index, input bit flush = 0
    );
        @(negedge clk);
        hit = is_hit;
        hit_key = lookup;
        refresh_en = enable;
        refresh_period = code;
        commit = accepted;
        commit_type = kind;
        commit_key = index;
        clear = flush;
        #1ns;
        check_due();

        @(posedge clk);
        if (flush) begin
            foreach (counts[k]) counts[k] = 0;
        end else if (accepted && kind != FRAME_RAW && int'(index) < DICT_SIZE) begin
            if (kind == FRAME_KEY)
                counts[index] += enable;
            else
                counts[index] = 0;
            if (kind == FRAME_REFRESH_SYNC) refreshes++;
        end
        #1ns;
        check_rows();
        check_due();
        checked_cycles++;
    endtask

    task automatic access_row(input key_t key, input logic [1:0] code, input bit enable = 1,
                              input int stalls = 0);
        frame_t kind;
        kind = (enable && counts[key] + 1 >= period(code)) ? FRAME_REFRESH_SYNC : FRAME_KEY;
        repeat (stalls) cycle(1, key, enable, code, 0, kind, key);
        cycle(1, key, enable, code, 1, kind, key);
    endtask

    task automatic test_periods();
        for (int code = 0; code < 4; code++) begin
            cycle(0, '0, 0, code[1:0], 1, FRAME_SYNC, LAST);
            repeat (2) begin
                repeat (period(code[1:0])-1) access_row(LAST, code[1:0]);
                if (!refresh_due) $fatal(1, "Missing refresh at P=%0d", period(code[1:0]));
                access_row(LAST, code[1:0], 1, 4);
                if (refresh_due || counts[LAST] != 0) $fatal(1, "Refresh did not restart interval");
            end
        end
    endtask

    task automatic test_updates();
        // Строки 0 и LAST независимы, даже когда индекс поиска при промахе равен 0.
        repeat (7) access_row('0, 1);
        repeat (10) access_row(LAST, 2);
        cycle(0, '0, 1, 1, 1, FRAME_RAW, '0);
        cycle(0, 'x, 0, 1, 1, FRAME_RAW, 'x);
        access_row(LAST, 1);          // 10 попаданий при P=32, затем P=8.
        repeat (2) access_row('0, 1, 0);
        access_row('0, 2);            // Увеличение периода, 7 -> 8.
        access_row('0, 1);            // Возврат к P=8, ближайшее попадание обновляет строку.
        repeat (7) access_row(LAST, 1);
        repeat (2) access_row(LAST, 1, 0);
        access_row(LAST, 1, 1, 5);    // Пауза не сбрасывает накопленный счёт.
        access_row('0, 1);
        repeat (7) access_row(LAST, 1);
        cycle(0, '0, 0, 1, 1, FRAME_SYNC, LAST);
        cycle(0, 'x, 0, 1, 1, FRAME_REFRESH_SYNC, '0);

        // Задействуем каждый физический адрес, в том числе 255 при DICT_SIZE=256.
        foreach (counts[k]) access_row(key_t'(k), 3);
        repeat (6) access_row(LAST, 1);
        cycle(1, LAST, 1, 1, 0, FRAME_REFRESH_SYNC, LAST);
        cycle(1, LAST, 1, 1, 1, FRAME_KEY, '0, 1); // clear важнее commit.
        access_row(LAST, 1);
        repeat (6) access_row(LAST, 1);
        reset_dut();
    endtask

    // В обычном прогоне проверяем комбинационный выход до фронта диагностики.
    // При отключённых assertions проверяем также блокировку записи по неверному адресу.
    task automatic test_invalid_keys();
        if (DICT_SIZE == (1 << $bits(key_t))) return;
        repeat (7) access_row('0, 1);
        for (int k = DICT_SIZE; k < (1 << $bits(key_t)); k++) begin
            @(negedge clk);
            commit = 0;
            hit = 1;
            hit_key = key_t'(k);
            #1ns;
            if (refresh_due !== 0) $fatal(1, "N=%0d invalid hit %0d selected a row", DICT_SIZE, k);
            hit = 0;
`ifdef SYNTHESIS
            cycle(1, key_t'(k), 1, 1, 1, FRAME_KEY, key_t'(k));
            cycle(0, '0, 1, 1, 1, FRAME_SYNC, key_t'(k));
            cycle(0, '0, 1, 1, 1, FRAME_REFRESH_SYNC, key_t'(k));
`endif
            cycle(0, '0, 1, 1, 1, FRAME_RAW, key_t'(k));
        end
        access_row('0, 1);
    endtask

    task automatic test_random();
        key_t key;
        logic [1:0] code;
        bit enable;
        repeat (1500) begin
            key = $urandom_range(3) ? key_t'($urandom_range(DICT_SIZE-1)) : LAST;
            code = 2'($urandom);
            enable = $urandom_range(3) != 0;
            case ($urandom_range(15))
                0: cycle(0, 'x, enable, code, 1, FRAME_RAW, key);
                1: cycle(0, '0, enable, code, 1, FRAME_SYNC, key);
                2: cycle(1, key, enable, code, 0, FRAME_KEY, key);
                default: access_row(key, code, enable, $urandom_range(2));
            endcase
        end
    endtask

    initial begin
        reset_dut();
        test_periods();
        test_updates();
        test_invalid_keys();
        test_random();
        $display("PASS DICT_SIZE=%0d checked cycles=%0d REFRESH_SYNC=%0d",
                 DICT_SIZE, checked_cycles, refreshes);
        done = 1;
    end
endmodule

// Источник моделирует сохранение решения контроллером. Подтверждение приходит
// только от реального входного handshake одноэлементного буфера.
module tdl_tx_refresh_buffer_test(output bit done);
    timeunit 1ns;
    timeprecision 1ps;

    import tdl_tx_pkg::*;
    bit clk, rst_n, clear, cancel_tx, valid, ready, hit;
    logic [2:0] key;
    logic due, accept, out_valid;
    frame_t out_type;
    logic [7:0] out_key;
    logic [12:0] out_data;
    frame_t kind;
    wire commit = valid && accept;
    always #10ns clk = !clk;

    tdl_tx_refresh #(.DICT_SIZE(6)) refresh (
        .clk(clk), .rst_n(rst_n), .clear(clear),
        .refresh_en(1'b1), .refresh_period(2'b01),
        .hit(hit), .hit_key(key), .refresh_due(due),
        .commit(commit), .commit_type(kind), .commit_key(key)
    );

    tdl_tx_frame_buffer #(.DICT_SIZE(6)) buffer (
        .clk(clk), .rst_n(rst_n), .clear(clear), .cancel_tx(cancel_tx),
        .s_desc_valid(valid), .s_desc_ready(accept), .s_desc_type(kind),
        .s_desc_key({5'b0, key}), .s_desc_data(13'h10c8),
        .m_desc_valid(out_valid), .m_desc_ready(ready && !cancel_tx),
        .m_desc_type(out_type), .m_desc_key(out_key), .m_desc_data(out_data)
    );

    task automatic send(input logic [2:0] row, input frame_t expected);
        @(negedge clk);
        key = row;
        hit = expected == FRAME_KEY || expected == FRAME_REFRESH_SYNC;
        valid = 1;
        ready = 1;
        #1ns;
        kind = hit ? (due ? FRAME_REFRESH_SYNC : FRAME_KEY) : expected;
        if (kind !== expected || !commit) $fatal(1, "Wrong decision or missing buffer commit");
        @(posedge clk);
        #1ns;
        if ({out_valid, out_type, out_key, out_data} !== {1'b1, expected, 5'b0, row, 13'h10c8})
            $fatal(1, "Incorrect buffered descriptor");
    endtask

    initial begin
        repeat (2) @(posedge clk);
        #1ns;
        rst_n = 1;
        send(3, FRAME_SYNC);
        send(5, FRAME_SYNC);
        repeat (2) send(3, FRAME_KEY);
        send(5, FRAME_KEY);
        repeat (5) send(3, FRAME_KEY);
        send(0, FRAME_RAW);

        // Первая попытка завершается заменой RAW в буфере, вторую отменяет FORCE.
        for (int attempt = 0; attempt < 2; attempt++) begin
            @(negedge clk);
            key = 3;
            hit = 1;
            ready = 0;
            #1ns;
            kind = due ? FRAME_REFRESH_SYNC : FRAME_KEY;
            repeat (5) begin
                @(posedge clk);
                if (commit !== 0 || due !== 1 || refresh.refresh_cnt[3] !== 7 ||
                    refresh.refresh_cnt[5] !== 1)
                    $fatal(1, "Stall changed refresh decision or counters");
            end
            @(negedge clk);
            ready = 1;
            cancel_tx = (attempt == 1);
            @(posedge clk);
            if (commit !== !cancel_tx) $fatal(1, "Wrong commit on release or cancellation");
            #1ns;
            if (attempt == 0) begin
                if (due !== 0 || out_type !== FRAME_REFRESH_SYNC || refresh.refresh_cnt[5] !== 1)
                    $fatal(1, "Expected REFRESH_SYNC only for row 3");
                repeat (7) send(3, FRAME_KEY);
            end else begin
                if (due !== 1 || refresh.refresh_cnt[3] !== 7 || out_type !== FRAME_KEY)
                    $fatal(1, "Cancelled REFRESH_SYNC changed state");
            end
        end
        clear = 1;
        @(posedge clk);
        #1ns;
        if (refresh.refresh_cnt !== '0 || due !== 0 || out_valid !== 0)
            $fatal(1, "Clear did not flush both blocks");
        $display("PASS buffer backpressure, simultaneous pop/push and FORCE cancellation");
        done = 1;
    end
endmodule

module tdl_tx_refresh_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    wire [4:0] done;
    bit test_passed;
    tdl_tx_refresh_test #(.DICT_SIZE(2))   test_min   (.done(done[0]));
    tdl_tx_refresh_test #(.DICT_SIZE(5))   test_small (.done(done[1]));
    tdl_tx_refresh_test #(.DICT_SIZE(255)) test_odd   (.done(done[2]));
    tdl_tx_refresh_test #(.DICT_SIZE(256)) test_max   (.done(done[3]));
    tdl_tx_refresh_buffer_test test_buffer (.done(done[4]));

    initial begin
        wait (&done);
        test_passed = 1;
        $display("All TX refresh tests passed.");
        $finish;
    end

    initial begin
        #200us;
        $fatal(1, "TX refresh timeout, done=%b", done);
    end
endmodule
