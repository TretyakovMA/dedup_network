`timescale 1ns/1ns

module tdl_rx_axis_arbiter_test #(
    parameter int NUM_CHANNELS = 4
) (
    output logic done
);

    typedef logic [31:0] word_t;
    typedef logic [NUM_CHANNELS-1:0] channel_mask_t;
    localparam channel_mask_t FIRST_CHANNEL = channel_mask_t'(1);
    localparam channel_mask_t LAST_CHANNEL  = FIRST_CHANNEL << (NUM_CHANNELS - 1);

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    channel_mask_t channel_en = '0;
    channel_mask_t fifo_valid;
    channel_mask_t fifo_pop;
    channel_mask_t fifo_push = '0;
    channel_mask_t fifo_full;
    logic [NUM_CHANNELS-1:0][31:0] fifo_write_data = '0;
    logic [NUM_CHANNELS-1:0][31:0] fifo_data;
    logic [NUM_CHANNELS-1:0][7:0] channel_tid = '0;

    word_t tdata;
    logic [7:0] tid;
    logic tvalid;
    logic tready = 1'b0;
    logic tlast;
    int transfers;

    always #10 clk = ~clk;

    for (genvar i = 0; i < NUM_CHANNELS; i++) begin : gen_fifo
        logic empty;

        fifo #(.WIDTH(32), .DEPTH(8)) source (
            .clk    (clk),
            .rst_n  (rst_n),
            .w_en   (fifo_push[i]),
            .w_data (fifo_write_data[i]),
            .r_en   (fifo_pop[i]),
            .r_data (fifo_data[i]),
            .full   (fifo_full[i]),
            .empty  (empty)
        );

        assign fifo_valid[i] = !empty;
    end

    tdl_rx_axis_arbiter #(.NUM_CHANNELS(NUM_CHANNELS)) dut (
        .clk               (clk),
        .rst_n             (rst_n),
        .channel_en        (channel_en),
        .fifo_valid        (fifo_valid),
        .fifo_data         (fifo_data),
        .channel_tid       (channel_tid),
        .fifo_pop          (fifo_pop),
        .m_axis_out_tdata  (tdata),
        .m_axis_out_tid    (tid),
        .m_axis_out_tvalid (tvalid),
        .m_axis_out_tready (tready),
        .m_axis_out_tlast  (tlast)
    );

    // Проверяем выбор и сигналы AXI на каждом фронте, включая такты без рукопожатия.
    always @(posedge clk) begin : scoreboard
        int next_priority;
        int held_channel;
        word_t expected_data;
        logic [7:0] expected_tid;
        int selected;
        int index;
        bit expected_valid;
        channel_mask_t expected_pop;

        if (!rst_n) begin
            next_priority = 0;
            held_channel  = -1;
            transfers     = 0;
            if ({tvalid, tlast, fifo_pop} !== '0)
                $fatal(1, "NUM_CHANNELS=%0d: active AXI output during reset", NUM_CHANNELS);
        end
        else begin
            if (|(fifo_push & fifo_full))
                $fatal(1, "NUM_CHANNELS=%0d: testbench attempted a write to a full FIFO", NUM_CHANNELS);

            selected = held_channel;
            if (held_channel == -1) begin
                for (int offset = 0; offset < NUM_CHANNELS; offset++) begin
                    index = (next_priority + offset) % NUM_CHANNELS;
                    if (fifo_valid[index] && channel_en[index]) begin
                        selected      = index;
                        expected_data = fifo_data[index];
                        expected_tid  = channel_tid[index];
                        break;
                    end
                end
            end

            expected_valid = (selected != -1);
            expected_pop = '0;
            if (expected_valid && tready) expected_pop = channel_mask_t'(1) << selected;
            if ({tvalid, tlast, fifo_pop} !== {expected_valid, 1'b0, expected_pop})
                $fatal(1, "NUM_CHANNELS=%0d: tvalid=%b tlast=%b pop=%b, expected %b/0/%b",
                       NUM_CHANNELS, tvalid, tlast, fifo_pop, expected_valid, expected_pop);
            if (expected_valid) begin
                if ({tdata, tid} !== {expected_data, expected_tid})
                    $fatal(1, "NUM_CHANNELS=%0d: channel %0d data/TID=%08h/%02h, expected %08h/%02h",
                           NUM_CHANNELS, selected, tdata, tid, expected_data, expected_tid);
                if (tready) begin
                    next_priority = (selected + 1) % NUM_CHANNELS;
                    held_channel = -1;
                    transfers++;
                end
                else begin
                    held_channel = selected;
                end
            end
        end
    end

    // Все входы стенда меняются на спаде системного такта.
    task automatic push_words(input channel_mask_t mask, input word_t value);
        fifo_push = mask;
        for (int i = 0; i < NUM_CHANNELS; i++) begin
            fifo_write_data[i] = value + (word_t'(i) << 16);
        end
        @(negedge clk);
        fifo_push = '0;
    endtask

    task automatic wait_empty;
        do @(negedge clk); while (|fifo_valid);
    endtask

    initial begin : run_tests
        int before_stall;
        int before_burst;

        done = 1'b0;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        for (int i = 0; i < NUM_CHANNELS; i++) begin
            channel_tid[i] = 8'h10 + 8'(i);
        end

        // Три полных обхода без пауз, начиная с нулевого канала.
        for (int i = 0; i < 3; i++) begin
            push_words('1, 32'hA000_0000 + word_t'(i));
        end
        channel_en = '1;
        tready = 1'b1;
        wait_empty();
        if (transfers != 3 * NUM_CHANNELS)
            $fatal(1, "NUM_CHANNELS=%0d: wrong transfer count after three full rounds", NUM_CHANNELS);

        // С нуля пропускаем пустой канал и, при трёх и более входах, выключенный непустой.
        before_stall = transfers;
        channel_en = '0;
        tready = 1'b0;
        push_words(LAST_CHANNEL, 32'hB000_0001);
        push_words(LAST_CHANNEL, 32'hB000_0002);
        if (NUM_CHANNELS > 2) begin
            push_words(FIRST_CHANNEL << 1, 32'hB000_0003);
        end
        channel_en = (NUM_CHANNELS > 2) ? ~(FIRST_CHANNEL << 1) : '1;
        @(negedge clk);

        // Меняем TID и разрешение выбранного канала. На нулевом канале появляется слово.
        channel_tid[NUM_CHANNELS-1] = 8'hFE;
        channel_en &= ~LAST_CHANNEL;
        if (NUM_CHANNELS > 1) begin
            push_words(FIRST_CHANNEL, 32'hB000_0004);
        end
        repeat (5) @(negedge clk);
        tready = 1'b1;
        repeat (4) @(negedge clk);
        if ((transfers != before_stall + 1 + (NUM_CHANNELS > 1)) || tvalid !== 1'b0)
            $fatal(1, "NUM_CHANNELS=%0d: masked FIFO was read or the held transfer was lost", NUM_CHANNELS);
        channel_en = '1;
        wait_empty();
        if (transfers != before_stall + 2 + (NUM_CHANNELS > 1) + (NUM_CHANNELS > 2))
            $fatal(1, "NUM_CHANNELS=%0d: missing word after re-enabling FIFOs", NUM_CHANNELS);

        // При периодических остановках все каналы должны выдать слова в порядке round-robin.
        before_burst = transfers;
        channel_en = '0;
        tready = 1'b0;
        for (int i = 0; i < 5; i++) begin
            push_words('1, 32'hC000_0000 + word_t'(i));
        end
        channel_en = '1;
        for (int i = 0; i < 10 * NUM_CHANNELS; i++) begin
            tready = i[0];
            @(negedge clk);
        end
        if (transfers != before_burst + 5 * NUM_CHANNELS || fifo_valid !== '0)
            $fatal(1, "NUM_CHANNELS=%0d: queues did not drain with periodic backpressure", NUM_CHANNELS);

        // Сбрасываем арбитр и FIFO при выставленном, но ещё не принятом слове.
        tready = 1'b0;
        push_words(LAST_CHANNEL, 32'hD000_0000);
        @(negedge clk);
        rst_n = 1'b0;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        tready = 1'b1;
        push_words('1, 32'hD000_0001);
        wait_empty();
        if (transfers != NUM_CHANNELS)
            $fatal(1, "NUM_CHANNELS=%0d: incorrect transfers after reset", NUM_CHANNELS);

        done = 1'b1;
    end
endmodule

module tdl_rx_axis_arbiter_tb_top;
    logic [3:0] done;

    tdl_rx_axis_arbiter_test #(.NUM_CHANNELS(1)) test_1 (.done(done[0]));
    tdl_rx_axis_arbiter_test #(.NUM_CHANNELS(2)) test_2 (.done(done[1]));
    tdl_rx_axis_arbiter_test #(.NUM_CHANNELS(3)) test_3 (.done(done[2]));
    tdl_rx_axis_arbiter_test #(.NUM_CHANNELS(4)) test_4 (.done(done[3]));

    initial begin
        wait (&done);
        $display("All RX AXI arbiter tests passed (NUM_CHANNELS=1, 2, 3, 4).");
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "RX AXI arbiter test timed out");
    end
endmodule
