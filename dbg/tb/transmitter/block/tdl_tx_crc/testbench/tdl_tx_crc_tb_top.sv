module tdl_tx_crc_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    bit clk;
    always #5ns clk = ~clk;
    logic rst_n, clear, start, short_frame, step, data_bit;
    logic [7:0] crc_value;
    bit test_passed;

    tdl_tx_crc dut (.*);

    // Эталон делит весь принятый префикс на полный полином в GF(2).
    // M*x^width + INIT*x^length задаёт делимое без дополнительных шагов на линии.
    function automatic logic [7:0] reference_crc(
        input bit is_key, input logic [71:0] message, input int length
    );
        logic [79:0] dividend, generator;
        int width;
        width = is_key ? 6 : 8;
        generator = is_key ? 80'h47 : 80'h107;
        dividend = {8'b0, message} << width;
        if (is_key) dividend ^= 80'h3f << length;
        for (int i = length - 1; i >= 0; i--)
            if (dividend[i+width]) dividend ^= generator << i;
        return dividend[7:0] ^ (is_key ? 8'h00 : 8'h55);
    endfunction

    bit key_mode;
    logic [71:0] prefix_bits;
    int length;
    logic [7:0] expected;
    int cycles, steps, rises, frames;

    task automatic check_crc(input logic [7:0] value);
        if (crc_value !== value)
            $fatal(1, "cycle=%0d KEY=%b length=%0d prefix=%h expected=%h got=%h",
                   cycles, key_mode, length, prefix_bits, value, crc_value);
    endtask

    task automatic tick(input bit load, input bit advance, input bit mode,
                        input bit serial_bit, input bit flush = 0);
        start = load;
        step = advance;
        short_frame = mode;
        data_bit = serial_bit;
        clear = flush;
        #1ns;
        if (rst_n) check_crc(expected); // входы ещё не захвачены
        @(posedge clk);
        cycles++;
        if (!rst_n || flush || load) begin
            key_mode = rst_n && !flush && load && mode;
            prefix_bits = '0;
            length = 0;
            expected = key_mode ? 8'h3f : 8'h55;
        end else if (advance) begin
            if (length >= 72) $fatal(1, "Reference message overflow");
            prefix_bits = {prefix_bits[70:0], serial_bit};
            length++;
            steps++;
            expected = reference_crc(key_mode, prefix_bits, length);
        end
        #1ns;
        check_crc(expected);
    endtask

    // Моделируем разрешения сериализатора при D=0. Последний спад совмещается
    // со start следующего кадра. На паузах и при выдаче самой CRC шагов нет.
    task automatic send_frame(input bit is_key, input logic [23:0] body,
                              input bit pauses = 0);
        int n, width, begin_cycle;
        logic [7:0] received;
        n = is_key ? 10 : 24;
        width = is_key ? 6 : 8;
        tick(1, 0, is_key, 0);
        begin_cycle = cycles;
        for (int i = n - 1; i >= 0; i--) begin
            if (pauses)
                repeat ($urandom_range(3)) tick(0, 0, !is_key, body[i]);
            tick(0, 1, !is_key, body[i]); // подъём защищённого бита
            rises++;
            if (i != 0) tick(0, 0, !is_key, body[i]); // спад
        end
        if (!pauses && cycles - begin_cycle != (is_key ? 19 : 47))
            $fatal(1, "Wrong cycle of final protected bit");
        if (length != n) $fatal(1, "Wrong step count");
        received = '0;
        for (int i = width - 1; i >= 0; i--) begin
            tick(0, 0, !is_key, data_bit); // спад, далее выставляется очередной бит CRC
            if (pauses)
                repeat ($urandom_range(4, 1)) tick(0, 0, !is_key, crc_value[i]);
            tick(0, 0, !is_key, crc_value[i]);
            rises++;
            received[i] = data_bit;
        end
        if (received !== expected || length != n)
            $fatal(1, "CRC field changed the result");
        frames++;
    endtask

    task automatic check_vectors();
        logic [71:0] digits;
        digits = "123456789";
        for (int mode = 0; mode < 2; mode++) begin
            tick(1, 0, mode, 0);
            for (int i = 71; i >= 0; i--) tick(0, 1, !mode, digits[i]);
            check_crc(mode ? 8'h3b : 8'ha1);
        end
        send_frame(0, 24'h4010c8);
        check_crc(8'hf2);
        send_frame(0, 24'h26b0c8);
        check_crc(8'h52);
        send_frame(0, 24'h06b0c8);
        check_crc(8'h11);
        send_frame(1, 10'b11_00110101);
        check_crc(8'h24);
        $display("PASS ASCII and four reference frames");
    endtask

    task automatic check_sequence();
        int old_steps, old_rises;
        old_steps = steps;
        old_rises = rises;
        send_frame(0, 24'h2010c8, 1);
        check_crc(8'h37);
        repeat (7) begin
            send_frame(1, 10'b11_00000000, 1);
            check_crc(8'h21);
        end
        send_frame(0, 24'h0010c8, 1);
        check_crc(8'h74);
        if (steps - old_steps != 118 || rises - old_rises != 176)
            $fatal(1, "Nine-frame sequence: wrong step/rise count");
        $display("PASS SYNC, seven KEY, REFRESH_SYNC with pauses");
    endtask

    task automatic check_reset();
        tick(1, 1, 1, 0); // start выше step
        repeat (4) tick(0, 1, 0, 0);
        tick(1, 1, 1, 1, 1); // clear выше обоих
        tick(0, 0, 1, 0);
        tick(1, 1, 0, 1);
        repeat (11) tick(0, 1, 1, 1);
        repeat (6) tick(0, 0, 1, 0); // отмена в защищённой части
        tick(0, 0, 0, 0, 1);
        tick(1, 0, 1, 0);
        repeat (10) tick(0, 1, 0, 1);
        repeat (3) tick(0, 0, 0, 1); // отмена во время выдачи CRC
        tick(0, 1, 1, 0, 1);
        tick(1, 0, 1, 0);
        repeat (5) tick(0, 1, 0, 0);
        rst_n = 0;
        #1ns;
        check_crc(8'h55); // до ближайшего фронта clk
        tick(1, 1, 1, 1);
        rst_n = 1;
        tick(0, 0, 1, 1);
        $display("PASS reset, cancellation and priorities");
    endtask

    initial begin
        rst_n = 0;
        tick(0, 0, 0, 0);
        rst_n = 1;
        check_reset();
        check_vectors();
        check_sequence();

        for (int k = 0; k < 256; k++) begin
            logic [12:0] sample;
            sample = $urandom;
            send_frame(1, {2'b11, k[7:0]}, 1);
            send_frame(0, {3'b001, k[7:0], sample}, 1);
            send_frame(0, {3'b000, k[7:0], sample}, 1);
        end
        for (int s = 0; s < 8192; s++)
            send_frame(0, {2'b01, 9'b0, s[12:0]});
        tick(0, 0, 0, 0);
        $display("PASS all keys and RAW samples, frames=%0d cycles=%0d", frames, cycles);
        test_passed = 1;
        $finish;
    end

    initial begin
        #10ms;
        $fatal(1, "TX CRC timeout");
    end
endmodule
