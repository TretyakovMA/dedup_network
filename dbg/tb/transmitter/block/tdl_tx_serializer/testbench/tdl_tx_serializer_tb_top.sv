module tdl_tx_serializer_test #(
    parameter int DICT_SIZE = 256
) (output bit done);
    timeunit 1ns;
    timeprecision 1ps;

    import tdl_tx_pkg::*;
    typedef struct packed {
        frame_t      kind;
        logic [7:0]  key;
        logic [12:0] sample;
        logic [15:0] div;
    } descriptor_t;

    localparam frame_t FRAME_KINDS[4] = '{FRAME_RAW, FRAME_KEY, FRAME_SYNC, FRAME_REFRESH_SYNC};

    bit clk;
    always #5ns clk = ~clk;
    logic rst_n, clear, send_en, busy, frame_done;
    logic [15:0] sdr_clk_div;
    frame_t frame_done_type, desc_type;
    logic desc_valid, desc_ready;
    logic [7:0] desc_key;
    logic [12:0] desc_data;
    logic sdr_data, sdr_clk, sdr_ready;
    int cycles, completed, chained;

    tdl_tx_serializer #(.DICT_SIZE(DICT_SIZE)) dut (.*);

    function automatic logic [31:0] with_crc(input logic [31:0] frame, input bit is_key);
        logic [31:0] body, dividend, poly;
        int width, length;
        width  = is_key ? 6 : 8;
        length = is_key ? 16 : 32;
        body = frame & (is_key ? 32'h0000_ffc0 : 32'hffff_ff00);
        dividend = body ^ (is_key ? (32'h3f << 10) : 32'h0);
        poly = is_key ? 32'h47 : 32'h107;
        for (int i = length - 1; i >= width; i--)
            if (dividend[i]) dividend ^= poly << (i - width);
        return body | (dividend ^ (is_key ? 32'h00 : 32'h55));
    endfunction

    function automatic logic [31:0] encode(input descriptor_t item);
        logic [31:0] bits;
        bits = '0;
        if (item.kind == FRAME_KEY) begin
            bits[15:14] = 2'b11;
            bits[13:6] = item.key;
        end else begin
            bits[20:8] = item.sample;
            if (item.kind == FRAME_RAW)
                bits[30] = 1;
            else begin
                bits[29] = (item.kind == FRAME_SYNC);
                bits[28:21] = item.key;
            end
        end
        return with_crc(bits, item.kind == FRAME_KEY);
    endfunction

    task automatic offer(input descriptor_t item, input bit valid = 1);
        desc_valid = valid;
        desc_type = item.kind;
        desc_key = item.key;
        desc_data = item.sample;
        sdr_clk_div = item.div;
    endtask

    // ready проверяется до фронта, зарегистрированные выходы после него.
    task automatic tick(input bit ready, input bit high, input bit data, input bit occupied,
                        input bit finish = 0, input frame_t kind = FRAME_RAW);
        @(posedge clk);
        cycles++;
        if (desc_ready !== ready)
            $fatal(1, "N=%0d cycle=%0d desc_ready=%b expected=%b", DICT_SIZE, cycles, desc_ready, ready);
        #1ns;
        if ({sdr_clk, sdr_data, busy, frame_done} !== {high, data, occupied, finish})
            $fatal(1, "N=%0d cycle=%0d clk/data/busy/done=%b expected=%b", DICT_SIZE, cycles,
                   {sdr_clk, sdr_data, busy, frame_done}, {high, data, occupied, finish});
        if (finish) begin
            if (frame_done_type !== kind) $fatal(1, "Wrong completed type");
            completed++;
        end
    endtask

    task automatic launch(input descriptor_t item);
        offer(item);
        send_en = 1;
        sdr_ready = 0; // Приём дескриптора не зависит от готовности линии.
        tick(1, 0, item.kind == FRAME_KEY, 1);
        desc_valid = 0;
        sdr_ready = 1;
    endtask

    // Проверяем каждый такт обеих фаз, в том числе при смене делителя на стыке.
    task automatic transmit(input descriptor_t item, input bit pauses = 0,
                            input bit chain = 0, input descriptor_t following = '0,
                            input bit stop_after_rise = 0);
        logic [31:0] bits;
        int n, d;
        bit first;
        bits = encode(item);
        n = item.kind == FRAME_KEY ? 16 : 32;
        d = item.div;
        offer(following, chain);
        for (int i = n - 1; i >= 0; i--) begin
            // Срываем последний такт низкой фазы поочерёдно обоими разрешениями.
            if (pauses) begin
                repeat (d) tick(0, 0, bits[i], 1);
                send_en = i[0];
                sdr_ready = !i[0];
                repeat ($urandom_range(3, 1)) tick(0, 0, bits[i], 1);
                send_en = 1;
                sdr_ready = 1;
            end
            repeat (d) tick(0, 0, bits[i], 1);
            tick(0, 1, bits[i], 1);
            if (pauses) begin
                sdr_ready = 0;
                send_en = (i == 0);
            end
            if (i == 0 && stop_after_rise) send_en = 0;
            repeat (d) tick(0, 1, bits[i], 1);
            if (i != 0) begin
                tick(0, 0, bits[i-1], 1);
            end else begin
                // Старый тип завершается независимо от приёма следующего.
                first = following.kind == FRAME_KEY;
                if (chain && send_en && following.kind != FRAME_RAW &&
                    (!(following.kind inside {FRAME_KEY, FRAME_SYNC, FRAME_REFRESH_SYNC}) ||
                     int'(following.key) >= DICT_SIZE))
                    first = bits[0]; // ошибка, новый кадр не запускается
                tick(send_en, 0, (chain && send_en) ? first : bits[0],
                     chain && send_en, 1, item.kind);
                if (chain && send_en) chained++;
            end
            sdr_ready = 1;
            send_en = 1;
        end
        desc_valid = 0;
    endtask

    task automatic clear_dut();
        send_en = 0;
        clear = 1;
        tick(0, 0, 0, 0);
        if (frame_done_type !== FRAME_RAW) $fatal(1, "Type not reset");
        clear = 0;
        desc_valid = 0;
        tick(0, 0, 0, 0);
    endtask

    task automatic check_vectors();
        descriptor_t raw, key, sync, refresh;
        raw     = '{FRAME_RAW,          8'hff, 13'h10c8, 16'd0};
        key     = '{FRAME_KEY,          8'h35, 13'h1fff, 16'd0};
        sync    = '{FRAME_SYNC,         8'h35, 13'h10c8, 16'd3};
        refresh = '{FRAME_REFRESH_SYNC, 8'h35, 13'h10c8, 16'd1};
        if (encode(raw) !== 32'h4010c8f2 || encode(key) !== 32'h0000cd64 ||
            encode(sync) !== 32'h26b0c852 || encode(refresh) !== 32'h06b0c811)
            $fatal(1, "Reference model disagrees with specification");
        launch(key);
        transmit(key, 0, 1, raw);
        transmit(raw, 0, 1, sync);
        transmit(sync, 1, 1, refresh);
        transmit(refresh, 1, 1, key);
        transmit(key, 1);
        tick(1, 0, 0, 0); // KEY 0xcd64, удержание последнего бита
        $display("PASS reference frames, back-to-back, pauses and divider changes");
    endtask

    task automatic check_cancel();
        descriptor_t key, raw;
        logic [31:0] bits;
        key = '{FRAME_KEY, 8'h01, 13'h0, 16'd0};
        raw = '{FRAME_RAW, 8'hff, 13'h123, 16'd2};
        bits = encode(key);
        launch(key);
        offer(raw);
        for (int i = 15; i > 0; i--) begin
            tick(0, 1, bits[i], 1);
            tick(0, 0, bits[i-1], 1);
        end
        send_en = 0; // FORCE на запланированном последнем подъёме CRC
        repeat (3) tick(0, 0, bits[0], 1);
        clear_dut();

        launch(key);
        transmit(key, 0, 1, raw, 1); // FORCE на последнем спаде при D=0
        clear_dut();
        launch(raw);
        transmit(raw, 0, 1, key, 1); // FORCE внутри последней высокой фазы
        clear_dut();

        launch(raw);
        repeat (2) tick(0, 0, 0, 1);
        tick(0, 1, 0, 1);
        send_en = 0; // обычная высокая фаза завершается, затем сброс
        repeat (2) tick(0, 1, 0, 1);
        tick(0, 0, 1, 1);
        clear_dut();

        launch(key);
        tick(0, 1, 1, 1);
        rst_n = 0;
        #1ns;
        if ({sdr_clk, sdr_data, frame_done, desc_ready, busy} !== '0)
            $fatal(1, "Asynchronous reset did not abort high phase");
        tick(0, 0, 0, 0);
        rst_n = 1;
        $display("PASS cancellation and reset N=%0d", DICT_SIZE);
    endtask

`ifdef SYNTHESIS
    // Отрицательные тесты при отключённой диагностике неверных дескрипторов.
    task automatic check_invalid();
        descriptor_t valid, bad;
        valid = '{FRAME_KEY, 8'd4, 13'd0, 16'd0};
        for (int code = 0; code < 8; code++) begin
            bad = '{frame_t'(code), 8'd4, 13'h1234, 16'd0};
            // Для зарезервированных типов ключ допустим, чтобы изолировать ошибку типа.
            case (bad.kind)
                FRAME_RAW: continue;
                FRAME_KEY, FRAME_REFRESH_SYNC: bad.key = 8'd5;
                FRAME_SYNC: bad.key = 8'hff;
                default: ;
            endcase
            send_en = 1;
            offer(bad);
            tick(1, 0, 0, 1);
            offer(valid);
            repeat (8) tick(0, 0, 0, 1);
            clear_dut();
            launch(valid);
            transmit(valid, 0, 1, bad);
            repeat (8) tick(0, 0, sdr_data, 1);
            clear_dut();
        end
        $display("PASS invalid keys and reserved types from IDLE and on last falling edge");
    endtask
`endif

    initial begin
        descriptor_t item;
        if ($bits(frame_t) != 3 || FRAME_RAW !== 3'b010 || FRAME_KEY !== 3'b110 ||
            FRAME_SYNC !== 3'b001 || FRAME_REFRESH_SYNC !== 3'b000)
            $fatal(1, "Incorrect descriptor type encoding");
        rst_n = 0;
        send_en = 0;
        clear = 0;
        sdr_ready = 1;
        offer('0);
        tick(0, 0, 0, 0);
        rst_n = 1;
        tick(0, 0, 0, 0);
        check_cancel();
        if (DICT_SIZE == 256) begin
            check_vectors();
            for (int k = 0; k < 256; k++) begin
                foreach (FRAME_KINDS[t]) begin
                    item = '{FRAME_KINDS[t], k[7:0], 13'($urandom), 16'($urandom_range(3))};
                    launch(item);
                    transmit(item, k % 7 == 0);
                end
            end
            item = '{FRAME_KEY, 8'hff, 13'h0, 16'hffff};
            launch(item);
            transmit(item);
        end else begin
            foreach (FRAME_KINDS[t]) begin
                item = '{FRAME_KINDS[t], (FRAME_KINDS[t] == FRAME_RAW ? 8'hff : 8'd4), 13'h1fff, 16'd1};
                launch(item);
                transmit(item, 1);
            end
            clear_dut();
`ifdef SYNTHESIS
            check_invalid();
`endif
        end
        tick(send_en, 0, sdr_data, 0);
        $display("PASS DICT_SIZE=%0d frames=%0d chained=%0d cycles=%0d",
                 DICT_SIZE, completed, chained, cycles);
        done = 1;
    end
endmodule

module tdl_tx_serializer_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    wire small_done, full_done;
    bit test_passed;
    tdl_tx_serializer_test #(.DICT_SIZE(5)) test_small (.done(small_done));
    tdl_tx_serializer_test #(.DICT_SIZE(256)) test_full (.done(full_done));

    initial begin
        wait (small_done && full_done);
        test_passed = 1;
        $display("All TX serializer tests passed.");
        $finish;
    end

    initial begin
        #40ms;
        $fatal(1, "TX serializer timeout");
    end
endmodule
