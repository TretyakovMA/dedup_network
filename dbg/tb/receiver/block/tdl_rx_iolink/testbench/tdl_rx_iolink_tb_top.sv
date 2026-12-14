`timescale 1ns/1ns

module tdl_rx_iolink_test #(
    parameter int NUM_CHANNELS = 3
) (
    input logic clk,
    output bit done
);
    localparam int LAST = NUM_CHANNELS - 1;
    localparam logic [31:0] CH_BASE = 32'h0100 + 32'h40 * LAST;
    localparam logic [31:0] CH_TID = CH_BASE + 32'h10;
    localparam logic [31:0] CH_INT_STATUS = CH_BASE + 32'h0C;
    localparam logic [3:0] READ_REQ     = 4'h1;
    localparam logic [3:0] WRITE_REQ    = 4'h2;
    localparam logic [3:0] POSTED_WRITE = 4'h3;
    localparam logic [3:0] READ_RESP    = 4'h8;
    localparam logic [3:0] WRITE_RESP   = 4'h9;
    localparam logic [3:0] OKAY         = 4'h0;
    localparam logic [3:0] DECERR       = 4'h1;
    localparam logic [3:0] HW_ERR       = 4'h2;
    typedef logic [31:0] word_t;
    typedef logic [7:0] id_t;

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

    logic global_stall_rd = 1'b0;
    logic global_stall_wr = 1'b0;
    logic global_delay_ack = 1'b0;
    logic global_rd_ack;
    logic global_rd_err;
    word_t global_rd_data;
    logic global_wr_ack;
    logic global_wr_err;
    logic [1:0] delayed_rd_ack;
    logic [1:0] delayed_wr_ack;
    logic delayed_rd_err;
    logic delayed_wr_err;
    word_t delayed_rd_data;
    word_t axis_count = 32'h1122_3344;
    rx_global_regs_pkg::rx_global_regs__in_t global_hw_in;
    logic [NUM_CHANNELS-1:0] key_oor_event = '0;
    logic [NUM_CHANNELS-1:0] key_oor_stat;

    logic msi_req_valid = 1'b0;
    logic msi_req_ready;
    word_t msi_req_addr = '0;
    word_t msi_req_data = '0;
    logic msi_sent;
    int msi_accepted;
    int msi_sent_count;
    int bank_accesses [NUM_CHANNELS+1];

    logic [NUM_CHANNELS-1:0] bit_arrival = '0;
    logic [NUM_CHANNELS-1:0][2:0] commands;
    int command_count;
    logic [2:0] last_command;

    tdl_rx_iolink #(.NUM_CHANNELS(NUM_CHANNELS)) dut (
        .clk, .rst_n,
        .iolink_rx_val       (rx_val),
        .iolink_rx_data      (rx_data),
        .iolink_rx_rdy       (rx_rdy),
        .iolink_tx_val       (tx_val),
        .iolink_tx_data      (tx_data),
        .iolink_tx_rdy       (tx_rdy),
        .s_cpuif_req         (bank_req),
        .s_cpuif_req_is_wr   (bank_wr),
        .s_cpuif_addr        (bank_addr),
        .s_cpuif_wr_data     (bank_wr_data),
        .s_cpuif_wr_biten    (bank_wr_biten),
        .s_cpuif_req_stall_rd(stall_rd),
        .s_cpuif_req_stall_wr(stall_wr),
        .s_cpuif_rd_ack      (rd_ack),
        .s_cpuif_rd_err      (rd_err),
        .s_cpuif_rd_data     (rd_data),
        .s_cpuif_wr_ack      (wr_ack),
        .s_cpuif_wr_err      (wr_err),
        .msi_req_valid, .msi_req_ready, .msi_req_addr, .msi_req_data,
        .msi_sent
    );

    // У реальных банков подтверждение сразу. Стенд также умеет задержать приём и ACK глобального банка.
    assign stall_rd[0] = global_stall_rd;
    assign stall_wr[0] = global_stall_wr;
    assign rd_ack[0]  = global_delay_ack ? delayed_rd_ack[1] : global_rd_ack;
    assign wr_ack[0]  = global_delay_ack ? delayed_wr_ack[1] : global_wr_ack;
    assign rd_err[0]  = global_delay_ack ? delayed_rd_err : global_rd_err;
    assign wr_err[0]  = global_delay_ack ? delayed_wr_err : global_wr_err;
    assign rd_data[0] = global_delay_ack ? delayed_rd_data : global_rd_data;

    always_comb begin
        global_hw_in = '{default: '0};
        global_hw_in.CNT_AXIS_OUT.value.next = axis_count;
    end

    rx_global_regs global_regs (
        .clk,
        .arst_n              (rst_n),
        .s_cpuif_req         (bank_req[0] && !(bank_wr ? global_stall_wr : global_stall_rd)),
        .s_cpuif_req_is_wr   (bank_wr),
        .s_cpuif_addr        (bank_addr),
        .s_cpuif_wr_data     (bank_wr_data),
        .s_cpuif_wr_biten    (bank_wr_biten),
        .s_cpuif_req_stall_rd(),
        .s_cpuif_req_stall_wr(),
        .s_cpuif_rd_ack      (global_rd_ack),
        .s_cpuif_rd_err      (global_rd_err),
        .s_cpuif_rd_data     (global_rd_data),
        .s_cpuif_wr_ack      (global_wr_ack),
        .s_cpuif_wr_err      (global_wr_err),
        .hwif_in             (global_hw_in),
        .hwif_out            ()
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            delayed_rd_ack  <= '0;
            delayed_wr_ack  <= '0;
            delayed_rd_err  <= 1'b0;
            delayed_wr_err  <= 1'b0;
            delayed_rd_data <= '0;
        end
        else begin
            delayed_rd_ack <= {delayed_rd_ack[0], global_delay_ack && global_rd_ack};
            delayed_wr_ack <= {delayed_wr_ack[0], global_delay_ack && global_wr_ack};
            if (global_rd_ack) begin
                delayed_rd_err  <= global_rd_err;
                delayed_rd_data <= global_rd_data;
            end
            if (global_wr_ack) delayed_wr_err <= global_wr_err;
        end
    end

    for (genvar i = 0; i < NUM_CHANNELS; i++) begin : gen_channel
        logic [3:0] int_enable, int_status;
        assign key_oor_stat[i] = int_status[1];
        tdl_rx_channel_regs #(.CH_INDEX(8'(i))) channel_regs (
            .clk, .rst_n,
            .s_cpuif_req         (bank_req[i+1]),
            .s_cpuif_req_is_wr   (bank_wr),
            .s_cpuif_addr        (bank_addr[5:0]),
            .s_cpuif_wr_data     (bank_wr_data),
            .s_cpuif_wr_biten    (bank_wr_biten),
            .s_cpuif_req_stall_rd(stall_rd[i+1]),
            .s_cpuif_req_stall_wr(stall_wr[i+1]),
            .s_cpuif_rd_ack      (rd_ack[i+1]),
            .s_cpuif_rd_err      (rd_err[i+1]),
            .s_cpuif_rd_data     (rd_data[i+1]),
            .s_cpuif_wr_ack      (wr_ack[i+1]),
            .s_cpuif_wr_err      (wr_err[i+1]),
            .bit_arrival(bit_arrival[i]), .fifo_empty(1'b1), .fifo_full(1'b0),
            .ch_fsm_state(2'b00), .fifo_level(7'd0), .valid_entries(9'd0),
            .crc_err_event(1'b0), .key_oor_event(key_oor_event[i]), .invalid_key_event(1'b0),
            .frame_lost_event(1'b0),
            .cnt_ch_decoded(32'd0), .cnt_ch_dropped(32'd0),
            .cnt_ch_crc_errors(32'd0), .cnt_ch_invalid_key(32'd0),
            .ch_soft_reset(commands[i][0]), .flush_ch_dict(commands[i][1]),
            .clr_ch_counters(commands[i][2]),
            .ch_int_enable(int_enable), .ch_int_status(int_status), .tid(),
            .msi_vector()
        );
    end

    always @(posedge clk) begin : monitor
        logic was_tx_stalled;
        word_t held_tx_word;
        logic was_bank_stalled;
        logic [NUM_CHANNELS+73:0] held_bank_req;

        if (!rst_n) begin
            was_tx_stalled   = 1'b0;
            was_bank_stalled = 1'b0;
            command_count    = 0;
            last_command     = '0;
            msi_accepted     = 0;
            msi_sent_count   = 0;
            foreach (bank_accesses[i]) bank_accesses[i] = 0;
        end
        else begin
            if (was_tx_stalled && ({tx_val, tx_data} !== {1'b1, held_tx_word}))
                $fatal(1, "Output changed while iolink_tx_rdy was low");
            was_tx_stalled = tx_val && !tx_rdy;
            held_tx_word = tx_data;

            if (!$onehot0(bank_req)) $fatal(1, "More than one CSR bank selected");
            if (was_bank_stalled && ({bank_req, bank_wr, bank_addr, bank_wr_data, bank_wr_biten} !== held_bank_req))
                $fatal(1, "CSR request changed while the bank was stalled");
            was_bank_stalled = |(bank_req & (bank_wr ? stall_wr : stall_rd));
            held_bank_req = {bank_req, bank_wr, bank_addr, bank_wr_data, bank_wr_biten};
            foreach (bank_accesses[i]) begin
                if (bank_req[i] && !(bank_wr ? stall_wr[i] : stall_rd[i])) bank_accesses[i]++;
            end

            if (|commands) begin
                if (!(rx_val && rx_rdy && bank_req[NUM_CHANNELS] && bank_wr))
                    $fatal(1, "%m command outside write-data handshake");
                command_count++;
                last_command = commands[LAST];
            end
            if (msi_req_valid && msi_req_ready) begin
                if ({tx_val, tx_data} !== {1'b1, 32'h3001_0F00})
                    $fatal(1, "%m invalid MSI start");
                msi_accepted++;
            end
            if (msi_sent && !(tx_val && tx_rdy)) $fatal(1, "%m spurious msi_sent");
            if (msi_sent) msi_sent_count++;
        end
    end

    function automatic word_t header(input logic [3:0] op, input id_t id, input logic [3:0] size,
                                     input logic [3:0] status, input logic [3:0] be = 4'd0);
        return {op, id, size, status, (op == READ_RESP ? 4'hF : be), 8'd0};
    endfunction

    task automatic send_word(input word_t data, input int gap = 0);
        repeat (gap + 1) @(negedge clk);
        rx_data = data;
        rx_val = 1'b1;
        do @(posedge clk); while (!rx_rdy);
        @(negedge clk);
        rx_val = 1'b0;
    endtask

    task automatic send_read(input id_t id, input word_t addr);
        send_word(header(READ_REQ, id, 4'd0, OKAY, 4'hF));
        send_word(addr, 2);
    endtask

    task automatic send_write(input logic [3:0] op, input id_t id, input word_t addr,
                              input word_t data, input logic [3:0] be);
        send_word(header(op, id, 4'd1, OKAY, be));
        send_word(addr, 1);
        send_word(data, 3);
    endtask

    task automatic await_tx;
        do @(negedge clk); while (!tx_val);
    endtask

    task automatic expect_word(input word_t data, input int stall_cycles = 2, input bit last_msi = 1'b0);
        await_tx();
        repeat (stall_cycles) @(negedge clk);
        tx_rdy = 1'b1;
        @(posedge clk);
        if ({tx_val, tx_data, msi_sent} !== {1'b1, data, last_msi})
            $fatal(1, "TX val/data/msi_sent=%b/%08h/%b, expected 1/%08h/%b", tx_val, tx_data, msi_sent, data, last_msi);
        @(negedge clk);
        tx_rdy = 1'b0;
    endtask

    task automatic expect_read(input id_t id, input word_t data, input logic [3:0] status = OKAY);
        expect_word(header(READ_RESP, id, 4'd1, status));
        expect_word(data);
    endtask

    task automatic expect_no_response;
        repeat (6) begin
            @(negedge clk);
            if (tx_val !== 1'b0) $fatal(1, "Unexpected iolink response %08h", tx_data);
        end
    endtask

    task automatic check_access;
        word_t expected, value;
        int count;

        // Все маски, в том числе нулевая. Чередуем подтверждаемые записи и POSTED_WRITE.
        expected = LAST;
        for (int mask = 0; mask < 16; mask++) begin
            value = 32'h1234_5678 ^ (32'h1111_1111 * mask);
            send_write(mask[0] ? POSTED_WRITE : WRITE_REQ, id_t'(mask), CH_BASE + 32'h14, value, mask[3:0]);
            if (!mask[0]) expect_word(header(WRITE_RESP, id_t'(mask), 0, OKAY));
            for (int b = 0; b < 4; b++) begin
                if (mask[b]) expected[8*b +: 8] = value[8*b +: 8];
            end
            send_read(8'h60, CH_BASE + 32'h14);
            expect_read(8'h60, expected);
        end

        // Неподтверждаемые записи в WO, W1C и RO не доходят до CPUIF.
        count = bank_accesses.sum();
        send_write(POSTED_WRITE, 0, 32'h04, '1, 4'hF);
        send_write(POSTED_WRITE, 0, 32'h14, '1, 4'hF);
        send_write(POSTED_WRITE, 0, CH_BASE, '1, 4'hF);
        send_write(POSTED_WRITE, 0, CH_INT_STATUS, '1, 4'hF);
        send_write(POSTED_WRITE, 0, CH_BASE + 4, '1, 4'hF);
        expect_no_response();
        if (bank_accesses.sum() != count) $fatal(1, "%m forbidden posted access");

        send_write(WRITE_REQ, 8'h61, 32'h14, '1, 4'hF);
        expect_word(header(WRITE_RESP, 8'h61, 0, OKAY));
        send_read(8'h62, 32'h14);
        expect_read(8'h62, axis_count);
        send_read(8'h63, CH_BASE);
        expect_read(8'h63, 0);
        send_read(8'h64, 32'h04);
        expect_read(8'h64, 0);

        // При новом бите FLUSH вместе с CLR отклоняется целиком. BE=0 исключает проверку.
        bit_arrival[LAST] = 1'b1;
        send_write(WRITE_REQ, 8'h65, CH_BASE, 6, 4'h1);
        expect_word(header(WRITE_RESP, 8'h65, 0, HW_ERR));
        send_write(WRITE_REQ, 8'h66, CH_BASE, 6, 4'h0);
        expect_word(header(WRITE_RESP, 8'h66, 0, OKAY));
        if (command_count != 0) $fatal(1, "%m rejected command had side effects");
        send_write(WRITE_REQ, 8'h67, CH_BASE, 7, 4'h1);
        expect_word(header(WRITE_RESP, 8'h67, 0, OKAY));
        if (command_count != 1 || last_command !== 3'b101) $fatal(1, "%m reset priority");
        bit_arrival[LAST] = 1'b0;
        send_write(WRITE_REQ, 8'h68, CH_BASE, 6, 4'h1);
        expect_word(header(WRITE_RESP, 8'h68, 0, OKAY));
        if (command_count != 2 || last_command !== 3'b110) $fatal(1, "%m valid FLUSH + CLR");

        // Следующий заголовок уже выставлен, пока банк подтверждает POSTED_WRITE.
        global_delay_ack = 1'b1;
        count = bank_accesses[0];
        send_write(POSTED_WRITE, 8'h69, 32'h10, 32'hFE22_0044, 4'hF);
        rx_val = 1'b1;
        rx_data = header(READ_REQ, 8'h6A, 0, OKAY, 4'hF);
        do begin
            @(posedge clk);
            if (rx_rdy !== 1'b0 || tx_val || bank_req != '0)
                $fatal(1, "%m transaction advanced before posted ACK");
        end while (!wr_ack[0]);
        @(posedge clk);
        if (!rx_rdy || bank_accesses[0] != count + 1) $fatal(1, "%m delayed posted ACK");
        @(negedge clk);
        rx_val = 1'b0;
        global_delay_ack = 1'b0;
        send_word(32'h10);
        expect_read(8'h6A, 32'hFE22_0044);
    endtask

    task automatic check_headers;
        int count;
        count = bank_accesses.sum();
        // Приоритет HW_ERR над DECERR, фиксированная длина при неверном SIZE.
        send_word(header(WRITE_REQ, 8'h70, 0, OKAY, 4'hF));
        send_word(CH_TID);
        send_word(32'hF000_0000);
        expect_word(header(WRITE_RESP, 8'h70, 0, HW_ERR));
        send_word(header(READ_REQ, 8'h71, 1, OKAY, 4'hF));
        send_word('1);
        expect_read(8'h71, 0, HW_ERR);
        send_word(header(READ_REQ, 8'h72, 0, 4'h1, 4'hF));
        send_word(CH_TID);
        expect_read(8'h72, 0, HW_ERR);
        send_word(header(WRITE_REQ, 8'h73, 1, OKAY, 4'hF) | 32'h80);
        send_word(CH_TID);
        send_word('1);
        expect_word(header(WRITE_RESP, 8'h73, 0, HW_ERR));
        send_word(header(POSTED_WRITE, 8'h74, 1, HW_ERR, 4'hF));
        send_word(CH_TID);
        send_word('0);
        expect_no_response();
        if (bank_accesses.sum() != count) $fatal(1, "%m malformed packet reached CPUIF");
        send_read(8'h75, CH_TID);
        expect_read(8'h75, 32'h7E);
    endtask

    // При непрерывном rdy проверяем каждое слово без пропуска тактов.
    task automatic take_now(input word_t data, input bit last_msi = 0);
        @(posedge clk);
        if ({tx_val, tx_rdy, tx_data, msi_sent} !== {2'b11, data, last_msi})
            $fatal(1, "%m expected %08h immediately, got val=%b data=%08h sent=%b",
                   data, tx_val, tx_data, msi_sent);
        @(negedge clk);
    endtask

    task automatic reset_link;
        rst_n = 1'b0;
        msi_req_valid = 1'b0;
        tx_rdy = 1'b0;
        #1;
        if ({tx_val, rx_rdy, msi_req_ready, msi_sent, bank_req} !== '0)
            $fatal(1, "%m active link during reset");
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
    endtask

    task automatic check_arbitration;
        reset_link();
        // Оба класса готовы к первому выбору. Начальный приоритет имеет CSR.
        send_read(8'h80, 32'h14);
        msi_req_valid = 1;
        msi_req_addr = 32'hCAFE_1000;
        msi_req_data = 32'hABCD_1234;
        tx_rdy = 1;
        take_now(header(READ_RESP, 8'h80, 1, OKAY));
        take_now(axis_count);
        take_now(32'h3001_0F00);
        msi_req_valid = 0;
        take_now(32'hCAFE_1000);
        take_now(32'hABCD_1234, 1);
        tx_rdy = 0;

        // Завершаем WRITE_RESP без паузы. Следующий спор выигрывает MSI.
        send_write(WRITE_REQ, 8'h81, CH_TID, 32'h5A, 4'h1);
        tx_rdy = 1;
        take_now(header(WRITE_RESP, 8'h81, 0, OKAY));
        tx_rdy = 0;
        send_read(8'h82, CH_TID);
        msi_req_valid = 1;
        @(posedge clk);
        if (!msi_req_ready || !tx_val || tx_data !== 32'h3001_0F00)
            $fatal(1, "%m MSI lost arbitration after WRITE_RESP");
        @(negedge clk);
        msi_req_valid = 0;
        msi_req_addr = '0;
        msi_req_data = '0;
        expect_word(32'h3001_0F00, 3);
        expect_word(32'hCAFE_1000, 0);
        expect_word(32'hABCD_1234, 3, 1);
        tx_rdy = 1;
        take_now(header(READ_RESP, 8'h82, 1, OKAY));
        take_now(32'h5A);
        tx_rdy = 0;
        if (msi_accepted != 2 || msi_sent_count != 2) $fatal(1, "%m duplicate or missing MSI");

        // Сброс отменяет и начатую передачу, и ожидающий ответ второго класса.
        msi_req_valid = 1;
        expect_word(32'h3001_0F00);
        msi_req_valid = 0;
        send_read(8'h83, CH_TID);
        reset_link();
        expect_no_response();
        send_read(8'h84, CH_TID);
        expect_read(8'h84, LAST);
    endtask


    initial begin : run_tests
        int accesses_before;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        // Сталл удерживает финальное входное слово и ровно один запрос к банку.
        global_stall_rd = 1'b1;
        global_delay_ack = 1'b1;
        fork
            send_read(8'h12, 32'h0014);
            begin
                do @(posedge clk); while (!bank_req[0] || bank_wr);
                repeat (3) @(negedge clk);
                if (rx_rdy || bank_accesses[0] != 0)
                    $fatal(1, "Global read accepted during stall");
                global_stall_rd = 1'b0;
            end
        join
        axis_count = 32'hAABB_CCDD;
        // Даже неожиданный WRITE_RESP ждёт завершения предыдущего ответа CSR.
        rx_data = header(WRITE_RESP, 8'hBC, 4'd0, 4'd2);
        rx_val = 1'b1;
        fork
            expect_read(8'h12, 32'h1122_3344);
            begin
                do begin
                    @(posedge clk);
                    if (rx_rdy !== 1'b0) $fatal(1, "Input accepted before end of CSR response");
                end while (!(tx_val && tx_rdy && tx_data == 32'h1122_3344));
            end
        join
        @(posedge clk);
        if (!rx_rdy) $fatal(1, "Input stalled after CSR response");
        @(negedge clk);
        rx_val = 1'b0;
        if (bank_accesses[0] != 1) $fatal(1, "Delayed read requested more than once");

        global_stall_wr = 1'b1;
        fork
            send_write(WRITE_REQ, 8'h13, 32'h0010, 32'h1122_3344, 4'b0101);
            begin
                do @(posedge clk); while (!bank_req[0] || !bank_wr);
                repeat (4) @(negedge clk);
                if (rx_rdy || bank_accesses[0] != 1 || tx_val)
                    $fatal(1, "Global write advanced during stall: rx_rdy=%b accesses=%0d tx_val=%b",
                           rx_rdy, bank_accesses[0], tx_val);
                global_stall_wr = 1'b0;
            end
        join
        expect_word(header(WRITE_RESP, 8'h13, 4'd0, OKAY));
        if (bank_accesses[0] != 2) $fatal(1, "Delayed write requested more than once");
        global_delay_ack = 1'b0;
        send_read(8'h14, 32'h0010);
        expect_read(8'h14, 32'hFE22_0044);

        // Последнее канальное окно, относительный адрес 0x10 и подтверждение в такт запроса.
        send_write(WRITE_REQ, 8'h21, CH_TID, 32'hABCD_EF7E, 4'h1);
        expect_word(header(WRITE_RESP, 8'h21, 4'd0, OKAY));
        send_read(8'h22, CH_TID);
        expect_read(8'h22, 32'h0000_007E);
        for (int i = 0; i < LAST; i++) begin
            send_read(8'h23, 32'h0110 + 32'h40 * i);
            expect_read(8'h23, i);
            if (bank_accesses[i+1] != 1) $fatal(1, "%m routing error on channel %0d", i);
        end
        if (bank_accesses[NUM_CHANNELS] != 2) $fatal(1, "%m last channel access count");

        key_oor_event[LAST] = 1'b1;
        @(negedge clk);
        key_oor_event[LAST] = 1'b0;
        send_write(WRITE_REQ, 8'h24, CH_INT_STATUS, 32'h0000_0002, 4'h2);
        expect_word(header(WRITE_RESP, 8'h24, 4'd0, OKAY));
        if (key_oor_stat[LAST] !== 1'b1) $fatal(1, "W1C ignored the byte mask");
        send_write(POSTED_WRITE, 8'h25, CH_INT_STATUS, 32'h0000_0002, 4'h1);
        expect_no_response();
        if (key_oor_stat[LAST] !== 1'b1) $fatal(1, "POSTED_WRITE cleared a W1C flag");
        send_write(WRITE_REQ, 8'h27, CH_INT_STATUS, 32'h0000_0002, 4'h1);
        expect_word(header(WRITE_RESP, 8'h27, 4'd0, OKAY));
        send_read(8'h26, CH_INT_STATUS);
        expect_read(8'h26, 32'h0000_0000);

        accesses_before = bank_accesses.sum();
        send_read(8'h31, 32'h0001_0014);
        expect_read(8'h31, '0, DECERR);
        send_write(WRITE_REQ, 8'h32, CH_TID + 1, '1, 4'hF);
        expect_word(header(WRITE_RESP, 8'h32, 4'd0, DECERR));
        send_read(8'h33, CH_TID + 32'h40);
        expect_read(8'h33, '0, DECERR);
        send_write(POSTED_WRITE, 8'h34, 32'h0001_0190, '1, 4'hF);
        expect_no_response();
        send_word(header(WRITE_REQ, 8'h35, 4'd2, OKAY, 4'hF));
        send_word(CH_TID);
        send_word(header(WRITE_RESP, 8'hFE, 4'd0, OKAY));
        expect_word(header(WRITE_RESP, 8'h35, 4'd0, HW_ERR));
        send_read(8'h36, 32'h00FC);
        expect_read(8'h36, '0, DECERR);
        send_write(WRITE_REQ, 8'h37, CH_BASE + 32'h3C, '1, 4'hF);
        expect_word(header(WRITE_RESP, 8'h37, 4'd0, DECERR));
        send_word(header(READ_REQ, 8'h38, 4'd0, OKAY, 4'h1));
        send_word(32'h0014);
        expect_read(8'h38, '0, HW_ERR);

        if (bank_accesses.sum() != accesses_before)
            $fatal(1, "%m invalid access reached a bank");
        check_access();
        check_headers();

        // После ответа CSR пакет MSI удерживает выход, пока следующий ответ готовится.
        send_read(8'h40, 32'h0014);
        await_tx();
        repeat (3) @(negedge clk);
        msi_req_valid = 1'b1;
        msi_req_addr  = 32'hFEE0_0000;
        msi_req_data  = 32'h3141_5926;
        expect_word(header(READ_RESP, 8'h40, 4'd1, OKAY), 4);
        expect_word(32'hAABB_CCDD, 4);
        do @(negedge clk); while (msi_accepted != 1);
        send_read(8'h41, CH_TID);

        // Поля следующего дескриптора не изменяют ни одного слова текущей MSI-записи.
        msi_req_addr = 32'hFEE0_0010;
        msi_req_data = 32'h0000_0002;
        expect_word(header(POSTED_WRITE, 8'h00, 4'd1, OKAY, 4'hF), 3);
        expect_word(32'hFEE0_0000, 5);
        expect_word(32'h3141_5926, 4, 1'b1);
        expect_read(8'h41, 32'h0000_007E);
        do @(negedge clk); while (msi_accepted != 2);
        msi_req_valid = 1'b0;

        send_word(header(WRITE_RESP, 8'hA0, 4'd0, OKAY));
        expect_word(header(POSTED_WRITE, 8'h00, 4'd1, OKAY, 4'hF));
        expect_word(32'hFEE0_0010);
        expect_word(32'h0000_0002, 2, 1'b1);
        if (msi_sent_count != 2) $fatal(1, "Expected one msi_sent pulse per completed packet");

        send_read(8'h42, 32'h0010);
        expect_read(8'h42, 32'hFE22_0044);
        send_word(header(WRITE_RESP, 8'hA1, 4'd0, DECERR));
        expect_no_response();

        // Сброс посреди входной записи.
        send_word(header(WRITE_REQ, 8'h51, 4'd1, OKAY, 4'hF));
        send_word(CH_TID);
        rst_n = 1'b0;
        #1;
        if ({tx_val, rx_rdy, msi_req_ready, bank_req} !== '0)
            $fatal(1, "Link remained active during reset");
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        expect_no_response();
        send_read(8'h52, CH_TID);
        expect_read(8'h52, LAST);
        if (bank_accesses[NUM_CHANNELS] != 1) $fatal(1, "Partial write survived reset");

        // Длина известного ответа определяется кодом даже при неверном SIZE.
        send_word(header(READ_RESP, 8'h53, 4'd0, OKAY));
        send_word(header(WRITE_REQ, 8'h54, 4'd1, OKAY, 4'hF));
        send_read(8'h55, CH_TID);
        expect_read(8'h55, LAST);
        send_word(32'hF000_0000);
        repeat (4) @(negedge clk);
        if (rx_rdy || tx_val || bank_req != '0) $fatal(1, "Unknown opcode did not lock the link");
        rst_n = 1'b0;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        send_read(8'h56, CH_TID);
        expect_read(8'h56, LAST);

        check_arbitration();
        done = 1'b1;
    end
endmodule

module tdl_rx_iolink_tb_top;
    logic clk = 1'b0;
    wire [3:0] done;

    always #10 clk = ~clk;

    for (genvar n = 1; n <= 4; n++) begin : gen_config
        tdl_rx_iolink_test #(.NUM_CHANNELS(n)) test_inst (.clk, .done(done[n-1]));
    end

    initial begin
        wait (&done);
        $display("All RX iolink tests passed (TDL v1.6, NUM_CHANNELS=1..4).");
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "RX iolink test timed out, done=%b", done);
    end
endmodule
