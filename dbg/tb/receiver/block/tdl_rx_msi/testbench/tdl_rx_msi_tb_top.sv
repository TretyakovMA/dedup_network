`timescale 1ns/1ns

module tdl_rx_msi_tb_top;

    localparam int NUM_CHANNELS = 3;
    localparam logic [3:0] READ_REQ     = 4'h1;
    localparam logic [3:0] WRITE_REQ    = 4'h2;
    localparam logic [3:0] POSTED_WRITE = 4'h3;
    localparam logic [3:0] READ_RESP    = 4'h8;
    localparam logic [3:0] WRITE_RESP   = 4'h9;
    typedef logic [31:0] word_t;
    typedef logic [7:0] id_t;
    typedef logic [NUM_CHANNELS-1:0][3:0] causes_t;

    localparam word_t GLOBAL_CTRL = 32'h00;
    localparam word_t MSI_ADDR    = 32'h10;
    localparam word_t CH0_INT_EN  = 32'h0108;
    localparam word_t CH0_INT_ST  = 32'h010C;
    localparam word_t CH0_VECTOR  = 32'h0114;
    localparam word_t CH1_INT_EN  = 32'h0148;
    localparam word_t CH2_INT_EN  = 32'h0188;
    localparam word_t CH2_INT_ST  = 32'h018C;
    localparam logic [3:0] CRC_ERR = 4'h1, KEY_OOR = 4'h2, INVALID_KEY = 4'h4, FRAME_LOST = 4'h8;
    localparam word_t MSI_HEADER = 32'h3001_0F00;
    localparam word_t INITIAL_ADDR = 32'hFEE0_0000;
    localparam word_t UPDATED_ADDR = 32'hFEE0_1000;
    localparam word_t UPDATED_VECTOR = 32'h1234_5678;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic rx_val = 1'b0;
    word_t rx_data = '0;
    logic rx_rdy;
    logic tx_val;
    word_t tx_data;
    logic tx_rdy = 1'b0;

    logic [NUM_CHANNELS:0] bank_req;
    logic bank_wr;
    logic [7:0] bank_addr;
    word_t bank_wr_data;
    word_t bank_wr_biten;
    logic [NUM_CHANNELS:0] stall_rd;
    logic [NUM_CHANNELS:0] stall_wr;
    logic [NUM_CHANNELS:0] rd_ack;
    logic [NUM_CHANNELS:0] rd_err;
    logic [NUM_CHANNELS:0][31:0] rd_data;
    logic [NUM_CHANNELS:0] wr_ack;
    logic [NUM_CHANNELS:0] wr_err;

    rx_global_regs_pkg::rx_global_regs__in_t global_hw_in = '{default: '0};
    rx_global_regs_pkg::rx_global_regs__out_t global_hw_out;
    causes_t events = '0;
    causes_t ch_int_enable, ch_int_status;
    logic [NUM_CHANNELS-1:0][31:0] channel_msi_vector;

    logic msi_req_valid;
    logic msi_req_ready;
    word_t msi_req_addr;
    word_t msi_req_data;
    logic msi_sent;
    int msi_accepted;
    int msi_sent_count;

    always #10 clk = ~clk;

    wire [3:0] unit_done;
    for (genvar n = 1; n <= 4; n++) begin : gen_unit
        tdl_rx_msi_test #(.N(n)) unit_test (.clk, .done(unit_done[n-1]));
    end

    tdl_rx_msi #(.NUM_CHANNELS(NUM_CHANNELS)) dut (
        .clk, .rst_n,
        .msi_en             (global_hw_out.RX_GLOBAL_CTRL.msi_en.value),
        .ch_int_enable, .ch_int_status,
        .msi_target_addr    (global_hw_out.RX_MSI_ADDR.msi_target_addr.value),
        .channel_msi_vector,
        .msi_req_valid, .msi_req_ready, .msi_req_addr, .msi_req_data,
        .msi_sent
    );

    tdl_rx_iolink #(.NUM_CHANNELS(NUM_CHANNELS)) iolink (
        .clk, .rst_n,
        .iolink_rx_val        (rx_val),
        .iolink_rx_data       (rx_data),
        .iolink_rx_rdy        (rx_rdy),
        .iolink_tx_val        (tx_val),
        .iolink_tx_data       (tx_data),
        .iolink_tx_rdy        (tx_rdy),
        .s_cpuif_req          (bank_req),
        .s_cpuif_req_is_wr    (bank_wr),
        .s_cpuif_addr         (bank_addr),
        .s_cpuif_wr_data      (bank_wr_data),
        .s_cpuif_wr_biten     (bank_wr_biten),
        .s_cpuif_req_stall_rd (stall_rd),
        .s_cpuif_req_stall_wr (stall_wr),
        .s_cpuif_rd_ack       (rd_ack),
        .s_cpuif_rd_err       (rd_err),
        .s_cpuif_rd_data      (rd_data),
        .s_cpuif_wr_ack       (wr_ack),
        .s_cpuif_wr_err       (wr_err),
        .msi_req_valid, .msi_req_ready, .msi_req_addr, .msi_req_data,
        .msi_sent
    );

    rx_global_regs global_regs (
        .clk,
        .arst_n              (rst_n),
        .s_cpuif_req         (bank_req[0]),
        .s_cpuif_req_is_wr   (bank_wr),
        .s_cpuif_addr        (bank_addr),
        .s_cpuif_wr_data     (bank_wr_data),
        .s_cpuif_wr_biten    (bank_wr_biten),
        .s_cpuif_req_stall_rd(stall_rd[0]),
        .s_cpuif_req_stall_wr(stall_wr[0]),
        .s_cpuif_rd_ack      (rd_ack[0]),
        .s_cpuif_rd_err      (rd_err[0]),
        .s_cpuif_rd_data     (rd_data[0]),
        .s_cpuif_wr_ack      (wr_ack[0]),
        .s_cpuif_wr_err      (wr_err[0]),
        .hwif_in            (global_hw_in),
        .hwif_out           (global_hw_out)
    );

    for (genvar i = 0; i < NUM_CHANNELS; i++) begin : gen_channel
        tdl_rx_channel_regs #(.CH_INDEX(8'(i))) channel_regs (
            .clk, .rst_n,
            .s_cpuif_req            (bank_req[i+1]),
            .s_cpuif_req_is_wr      (bank_wr),
            .s_cpuif_addr           (bank_addr[5:0]),
            .s_cpuif_wr_data        (bank_wr_data),
            .s_cpuif_wr_biten       (bank_wr_biten),
            .s_cpuif_req_stall_rd   (stall_rd[i+1]),
            .s_cpuif_req_stall_wr   (stall_wr[i+1]),
            .s_cpuif_rd_ack         (rd_ack[i+1]),
            .s_cpuif_rd_err         (rd_err[i+1]),
            .s_cpuif_rd_data        (rd_data[i+1]),
            .s_cpuif_wr_ack         (wr_ack[i+1]),
            .s_cpuif_wr_err         (wr_err[i+1]),
            .bit_arrival(1'b0), .fifo_empty(1'b1), .fifo_full(1'b0),
            .ch_fsm_state(2'b00), .fifo_level(7'd0), .valid_entries(9'd0),
            .crc_err_event(events[i][0]), .key_oor_event(events[i][1]),
            .invalid_key_event(events[i][2]), .frame_lost_event(events[i][3]),
            .cnt_ch_decoded(32'd0), .cnt_ch_dropped(32'd0),
            .cnt_ch_crc_errors(32'd0), .cnt_ch_invalid_key(32'd0),
            .ch_soft_reset(), .flush_ch_dict(), .clr_ch_counters(),
            .ch_int_enable(ch_int_enable[i]), .ch_int_status(ch_int_status[i]), .tid(),
            .msi_vector(channel_msi_vector[i])
        );
    end

    always @(posedge clk) begin : monitor
        logic was_tx_stalled;
        word_t held_tx_word;

        if (!rst_n) begin
            was_tx_stalled  = 1'b0;
            msi_accepted    = 0;
            msi_sent_count  = 0;
        end
        else begin
            if (was_tx_stalled && ({tx_val, tx_data} !== {1'b1, held_tx_word}))
                $fatal(1, "MSI or CSR output changed during iolink stall");
            was_tx_stalled = tx_val && !tx_rdy;
            held_tx_word = tx_data;

            if (msi_accepted != msi_sent_count && msi_req_valid)
                $fatal(1, "MSI offered while another packet is in flight");
            if (msi_req_valid && msi_req_ready) begin
                if ({tx_val, tx_data} !== {1'b1, MSI_HEADER})
                    $fatal(1, "MSI start must coincide with the first header cycle");
                msi_accepted++;
            end
            if (msi_sent && !(tx_val && tx_rdy && msi_accepted == msi_sent_count + 1))
                $fatal(1, "Unexpected msi_sent");
            if (msi_sent) msi_sent_count++;
        end
    end

    function automatic word_t header(input logic [3:0] op, input id_t id, input logic [3:0] size,
                                     input logic [3:0] status = 4'd0, input logic [3:0] be = 4'd0);
        return {op, id, size, status, (op == READ_REQ || op == READ_RESP ? 4'hF : be), 8'd0};
    endfunction

    task automatic send_word(input word_t data);
        @(negedge clk);
        rx_data = data;
        rx_val = 1'b1;
        do @(posedge clk); while (!rx_rdy);
        @(negedge clk);
        rx_val = 1'b0;
    endtask

    task automatic write_reg(input word_t addr, input word_t data);
        send_word(header(POSTED_WRITE, 8'hE0, 4'd1, 4'd0, 4'hF));
        send_word(addr);
        send_word(data);
    endtask

    task automatic clear_flags(input word_t addr, input word_t mask);
        send_word(header(WRITE_REQ, 8'hE1, 4'd1, 4'd0, 4'hF));
        send_word(addr);
        send_word(mask);
        expect_word(header(WRITE_RESP, 8'hE1, 4'd0));
    endtask

    task automatic send_read(input id_t id, input word_t addr);
        send_word(header(READ_REQ, id, 4'd0));
        send_word(addr);
    endtask

    task automatic pulse_events(input logic [3:0] ch0, ch1 = 0, ch2 = 0);
        @(negedge clk);
        events = {ch2, ch1, ch0};
        @(negedge clk);
        events = '0;
    endtask

    task automatic await_tx;
        do @(negedge clk); while (!tx_val);
    endtask

    task automatic expect_word(input word_t data, input bit last_msi = 1'b0);
        await_tx();
        repeat (3) @(negedge clk);
        tx_rdy = 1'b1;
        @(posedge clk);
        if ({tx_val, tx_data, msi_sent} !== {1'b1, data, last_msi})
            $fatal(1, "iolink val/data/sent=%b/%08h/%b, expected 1/%08h/%b", tx_val, tx_data, msi_sent, data, last_msi);
        @(negedge clk);
        tx_rdy = 1'b0;
    endtask

    task automatic expect_msi(input word_t addr, input word_t data);
        expect_word(MSI_HEADER);
        expect_word(addr);
        expect_word(data, 1'b1);
    endtask

    task automatic expect_quiet;
        repeat (6) begin
            @(negedge clk);
            if ({tx_val, msi_req_valid, msi_sent} !== '0)
                $fatal(1, "Unexpected packet or duplicate MSI request, tx_data=%08h", tx_data);
        end
    endtask

    task automatic reset_dut;
        @(negedge clk);
        rst_n = 1'b0;
        #1;
        if ({msi_req_valid, tx_val, msi_sent} !== '0) $fatal(1, "MSI active during reset");
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
    endtask

    task automatic enable_all;
        write_reg(CH0_INT_EN, 32'hF);
        write_reg(CH1_INT_EN, 32'hF);
        write_reg(CH2_INT_EN, 32'hF);
        write_reg(GLOBAL_CTRL, 32'h2);
    endtask

    initial begin : run_tests
        reset_dut();
        // Флаги без MSI_EN сохраняются. После разрешения две причины дают один пакет.
        pulse_events(CRC_ERR | FRAME_LOST);
        write_reg(CH0_INT_EN, 32'hF);
        expect_quiet();
        send_read(8'h10, CH0_INT_ST);
        expect_word(header(READ_RESP, 8'h10, 4'd1));
        expect_word(32'h9);
        write_reg(GLOBAL_CTRL, 32'h2);
        expect_msi(INITIAL_ADDR, 0);
        pulse_events(CRC_ERR | FRAME_LOST);
        expect_quiet();

        // Новая причина при остальных активных флагах, без WRITE_RESP от ЦПУ.
        pulse_events(INVALID_KEY);
        expect_msi(INITIAL_ADDR, 0);
        pulse_events(KEY_OOR);
        expect_msi(INITIAL_ADDR, 0);
        if (ch_int_status[0] !== 4'hF) $fatal(1, "MSI cleared interrupt flags");

        // Повторное разрешение источника и глобальной маски создаёт новые фронты.
        write_reg(CH0_INT_EN, 32'hE);
        expect_quiet();
        write_reg(CH0_INT_EN, 32'hF);
        expect_msi(INITIAL_ADDR, 0);
        write_reg(GLOBAL_CTRL, 0);
        expect_quiet();
        write_reg(GLOBAL_CTRL, 2);
        expect_msi(INITIAL_ADDR, 0);

        // W1C и повторная ошибка в одном такте оставляют бит установленным.
        send_word(header(WRITE_REQ, 8'h20, 4'd1, 4'd0, 4'hF));
        send_word(CH0_INT_ST);
        @(negedge clk);
        events[0] = CRC_ERR;
        rx_data = 32'h1;
        rx_val = 1'b1;
        @(posedge clk);
        if (!rx_rdy) $fatal(1, "W1C not accepted on error cycle");
        @(negedge clk);
        rx_val = 1'b0;
        events = '0;
        expect_word(header(WRITE_RESP, 8'h20, 4'd0));
        if (ch_int_status[0] !== 4'hF) $fatal(1, "W1C overrode simultaneous error");
        expect_quiet();
        clear_flags(CH0_INT_ST, 32'hF);
        pulse_events(CRC_ERR);
        expect_msi(INITIAL_ADDR, 0);
        if (msi_accepted != 6 || msi_sent_count != 6) $fatal(1, "Wrong MSI count after rearming");

        // Одновременные события, удержание заголовка и отмена до старта.
        reset_dut();
        enable_all();
        pulse_events(CRC_ERR, KEY_OOR, CRC_ERR | FRAME_LOST);
        await_tx();
        if (tx_data !== MSI_HEADER) $fatal(1, "Wrong MSI opcode or request ID");
        write_reg(MSI_ADDR, UPDATED_ADDR);
        write_reg(CH0_VECTOR, UPDATED_VECTOR);
        write_reg(CH0_INT_EN, 0);
        write_reg(CH1_INT_EN, 0);
        write_reg(CH2_INT_EN, 32'h8);
        // Канал 0 уже начал пакет, 1 отменён, у 2 остаётся одна причина.
        expect_msi(INITIAL_ADDR, 0);
        expect_msi(UPDATED_ADDR, 2);
        expect_quiet();
        write_reg(CH0_INT_EN, 32'hF);
        expect_msi(UPDATED_ADDR, UPDATED_VECTOR);
        expect_quiet();

        // Во время ответа CSR генератор объединяет причины и не сдвигает приоритет.
        reset_dut();
        enable_all();
        send_read(8'h21, MSI_ADDR);
        await_tx();
        pulse_events(CRC_ERR, KEY_OOR, FRAME_LOST);
        pulse_events(KEY_OOR);
        if ({msi_req_valid, msi_req_ready, msi_req_data} !== {2'b10, 32'd0})
            $fatal(1, "No pending channel 0 during CSR stall");
        expect_word(header(READ_RESP, 8'h21, 4'd1));
        expect_word(INITIAL_ADDR);
        await_tx();
        pulse_events(INVALID_KEY);
        // Новый запрос канала 0 ждёт обхода 1 и 2. Лишний WRITE_RESP игнорируется.
        send_word(header(WRITE_RESP, 8'h00, 4'd0));
        expect_msi(INITIAL_ADDR, 0);
        expect_msi(INITIAL_ADDR, 1);
        expect_msi(INITIAL_ADDR, 2);
        expect_msi(INITIAL_ADDR, 0);
        expect_quiet();
        if (msi_accepted != 4 || msi_sent_count != 4) $fatal(1, "MSI coalescing or round-robin failed");

        // Пока заголовок канала 1 удерживается, W1C снимает ожидающую причину канала 2.
        pulse_events(0, INVALID_KEY, INVALID_KEY);
        await_tx();
        send_word(header(WRITE_REQ, 8'h22, 4'd1, 4'd0, 4'hF));
        send_word(CH2_INT_ST);
        send_word(32'h4);
        expect_msi(INITIAL_ADDR, 1);
        expect_word(header(WRITE_RESP, 8'h22, 4'd0));
        expect_quiet();

        // Отключение MSI отменяет ожидание, сохраняя уже начатый пакет.
        pulse_events(FRAME_LOST, CRC_ERR);
        await_tx();
        write_reg(GLOBAL_CTRL, 0);
        expect_msi(INITIAL_ADDR, 0);
        expect_quiet();

        // На фронте передачи вектора генератор видит новый флаг из банка CSR.
        reset_dut();
        enable_all();
        pulse_events(CRC_ERR);
        expect_word(MSI_HEADER);
        expect_word(INITIAL_ADDR);
        pulse_events(KEY_OOR);
        tx_rdy = 1'b1;
        @(posedge clk);
        if ({tx_val, tx_data, msi_sent, ch_int_status[0]} !== {1'b1, 32'd0, 1'b1, 4'h3})
            $fatal(1, "Expected KEY_OOR on msi_sent");
        @(negedge clk);
        tx_rdy = 1'b0;
        expect_msi(INITIAL_ADDR, 0);
        expect_quiet();

        // Аппаратный сброс отменяет начатый пакет и ожидающие уведомления.
        pulse_events(0, CRC_ERR, KEY_OOR);
        expect_word(MSI_HEADER);
        reset_dut();
        enable_all();
        expect_quiet();
        pulse_events(FRAME_LOST, FRAME_LOST);
        expect_msi(INITIAL_ADDR, 0);
        expect_msi(INITIAL_ADDR, 1);
        expect_quiet();
        if (msi_accepted != 2 || msi_sent_count != 2) $fatal(1, "Stale MSI survived reset");

        wait (&unit_done);
        $display("All RX MSI tests passed (TDL v1.6, POSTED_WRITE, NUM_CHANNELS=1..4).");
        $finish;
    end


    initial begin
        #100000;
        $fatal(1, "RX MSI test timed out");
    end
endmodule

// Проверка интерфейса генератора при произвольной задержке выдачи разрешения iolink.
module tdl_rx_msi_test #(parameter int N = 1) (input logic clk, output bit done);
    logic rst_n = 0, msi_en = 0, msi_req_ready = 0, msi_sent = 0;
    logic [N-1:0][3:0] ch_int_enable = '1, ch_int_status = '0;
    logic [N-1:0][31:0] channel_msi_vector;
    logic [31:0] msi_target_addr = 0, msi_req_addr, msi_req_data;
    logic msi_req_valid;

    tdl_rx_msi #(.NUM_CHANNELS(N)) dut (.*);

    initial begin
        for (int i = 0; i < N; i++) channel_msi_vector[i] = i;
        repeat (2) @(negedge clk);
        rst_n = 1;
        msi_en = 1;
        ch_int_status[N-1] = 4'h9;
        @(negedge clk);
        if (!msi_req_valid || msi_req_data !== N-1) $fatal(1, "%m missing candidate");
        ch_int_enable[N-1] = 4'h1;
        @(negedge clk);
        if (!msi_req_valid) $fatal(1, "%m partial mask canceled all causes");
        ch_int_status[N-1] = 4'h8;
        @(negedge clk);
        if (msi_req_valid) $fatal(1, "%m W1C did not cancel last enabled cause");

        ch_int_enable = '1;
        ch_int_status = '1;
        @(negedge clk);
        msi_target_addr = 32'h1234_5678;
        channel_msi_vector[0] = 32'hACE0;
        // Повторно разрешаем все причины выбранного канала во время его передачи.
        // В следующем круге он должен уступить каждому из остальных каналов.
        for (int k = 0; k < 2*N; k++) begin
            int ch;
            ch = k % N;
            msi_req_ready = 1;
            @(posedge clk);
            if ({msi_req_valid, msi_req_addr, msi_req_data} !==
                {1'b1, msi_target_addr, channel_msi_vector[ch]})
                $fatal(1, "%m expected channel %0d, got %h", ch, msi_req_data);
            @(negedge clk);
            msi_req_ready = 0;
            ch_int_enable[ch] = '0;
            @(negedge clk);
            if (msi_req_valid) $fatal(1, "%m request before msi_sent");
            if (k < N) ch_int_enable[ch] = '1;
            msi_sent = 1;
            @(negedge clk);
            msi_sent = 0;
        end
        if (msi_req_valid) $fatal(1, "%m stale request");
        done = 1;
    end
endmodule
