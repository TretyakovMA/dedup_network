module tdl_rx_crc_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    localparam logic [31:0] RAW          = 32'h4010_C8F2;
    localparam logic [31:0] SYNC         = 32'h26B0_C852;
    localparam logic [31:0] REFRESH_SYNC = 32'h06B0_C811;
    localparam logic [31:0] KEY          = 32'h0000_CD64;

    bit clk;
    logic rst_n = 1'b1;
    logic clear = 1'b0;
    logic step = 1'b0;
    logic [4:0] bit_pos = '0;
    logic data_bit = 1'b0;
    logic crc_valid;
    logic crc_ok;

    always #10ns clk = ~clk;

    tdl_rx_crc dut (.clk, .rst_n, .clear, .step, .bit_pos, .data_bit, .crc_valid, .crc_ok);

    // Эталон делит целиком подготовленное слово на полином.
    function automatic logic [7:0] reference_crc(input logic [23:0] payload, input bit is_key);
        int width, data_bits;
        logic [31:0] dividend, divisor;

        width     = is_key ? 6 : 8;
        data_bits = is_key ? 10 : 24;
        divisor   = (32'h1 << width) | 32'h7;
        dividend  = 32'(payload) << width;
        if (is_key) dividend ^= (32'h3f << data_bits);

        for (int i = data_bits + width - 1; i >= width; i--) begin
            if (dividend[i]) dividend ^= divisor << (i - width);
        end
        return 8'(dividend) ^ (is_key ? 8'h00 : 8'h55);
    endfunction

    task automatic check_result(input bit valid, input bit ok);
        if ({crc_valid, crc_ok} !== {valid, ok})
            $fatal(1, "CRC at %0t: pos=%0d data=%b step=%b clear=%b rst_n=%b, got %b/%b expected %b/%b",
                   $time, bit_pos, data_bit, step, clear, rst_n, crc_valid, crc_ok, valid, ok);
    endtask

    task automatic cycle(
        input int position,
        input bit value,
        input bit take = 1'b1,
        input bit cancel = 1'b0,
        input bit valid = 1'b0,
        input bit ok = 1'b0
    );
        @(negedge clk);
        bit_pos  = 5'(position);
        data_bit = value;
        step     = take;
        clear    = cancel;
        @(posedge clk);
        check_result(valid, ok);
    endtask

    task automatic send_frame(
        input logic [31:0] word,
        input int length,
        input bit good = 1'b1,
        input bit with_pauses = 1'b0
    );
        for (int pos = 0; pos < length; pos++) begin
            if (with_pauses && (pos == 1 || pos == 4 || pos == ((length == 16) ? 10 : 24) ||
                                pos == length - 1)) begin
                // Даже позиции начала и окончания кадра на входе игнорируются при step=0.
                cycle(0, ~word[length-1], 0);
                cycle(length-1, ~word[0], 0);
                repeat (6) cycle(pos, ~word[length-1-pos], 0);
            end
            cycle(pos, word[length-1-pos], 1, 0, pos == length-1, good && pos == length-1);
        end
    endtask

    task automatic cancel_frame(input logic [31:0] word, input int length, input int abort_pos);
        for (int pos = 0; pos < abort_pos; pos++) begin
            cycle(pos, word[length-1-pos]);
        end
        cycle(abort_pos, word[length-1-abort_pos], 1, 1);
        cycle(length-1, word[0], 0);
    endtask

    initial begin : run_tests
        logic [23:0] payload;
        logic [31:0] long_word;
        logic [15:0] key_word;

        #1ns rst_n = 1'b0;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        // §9.1. Смена формата и новый INIT без свободных тактов между кадрами.
        send_frame(RAW, 32);
        send_frame(KEY, 16);
        send_frame(SYNC, 32);
        send_frame(REFRESH_SYNC, 32);
        send_frame(32'h0000_E00B, 16);
        send_frame(RAW, 32, 1, 1);
        send_frame(KEY, 16, 1, 1);

        // Проверяем инверсию каждого бита, который не меняет тип кадра.
        for (int i = 0; i < 21; i++) begin
            send_frame(RAW ^ (32'h1 << i), 32, 0);
        end
        for (int i = 0; i < 29; i++) begin
            send_frame(SYNC ^ (32'h1 << i), 32, 0);
            send_frame(REFRESH_SYNC ^ (32'h1 << i), 32, 0);
        end
        for (int i = 0; i < 14; i++) begin
            send_frame(KEY ^ (32'h1 << i), 16, 0);
        end
        send_frame(32'h0000_C021, 16);
        for (int i = 0; i < 32; i++) begin
            send_frame(32'h0000_C000 | 32'(i), 16, 0);
        end

        // Имитация clear от десериализатора на запрещённом префиксе и резерве RAW.
        cancel_frame(32'h0000_8000, 16, 1);
        send_frame(SYNC, 32);
        for (int pos = 2; pos <= 10; pos++) begin
            cancel_frame(RAW | (32'h1 << (31-pos)), 32, pos);
            send_frame(KEY, 16);
        end
        cancel_frame(KEY, 16, 15);
        send_frame(REFRESH_SYNC, 32);
        cancel_frame(RAW, 32, 31);
        send_frame(KEY, 16);

        // Аппаратный сброс подавляет уже выставленный результат до фронта clk.
        for (int pos = 0; pos < 15; pos++) begin
            cycle(pos, KEY[15-pos]);
        end
        @(negedge clk);
        bit_pos  = 5'd15;
        data_bit = KEY[0];
        #1ns;
        check_result(1, 1);
        rst_n = 1'b0;
        #1ns;
        check_result(0, 0);
        @(negedge clk);
        step  = 1'b0;
        rst_n = 1'b1;
        send_frame(RAW, 32);

        // Все ключи и случайные длинные кадры сверяем с независимым эталоном.
        for (int k = 0; k < 256; k++) begin
            payload   = {14'b0, 2'b11, 8'(k)};
            key_word  = {payload[9:0], 6'(reference_crc(payload, 1))};
            send_frame({16'b0, key_word}, 16);
            case (k % 3)
                0: payload = {11'b01000000000, 13'($urandom())};
                1: payload = {3'b001, 21'($urandom())};
                2: payload = {3'b000, 21'($urandom())};
            endcase
            long_word = {payload, reference_crc(payload, 0)};
            send_frame(long_word, 32);
        end

        cycle(31, 0, 0);
        $display("All RX CRC tests passed (CRC-6 and CRC-8).");
        $finish;
    end

    initial begin
        #500us;
        $fatal(1, "RX CRC test timed out");
    end
endmodule
