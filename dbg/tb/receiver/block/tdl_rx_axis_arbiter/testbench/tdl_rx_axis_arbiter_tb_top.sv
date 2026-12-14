`timescale 1ns/1ns

module tdl_rx_axis_arbiter_test #(
    parameter int NUM_CHANNELS = 4
) (
    output logic done
);
    localparam int FIFO_DEPTH = 8;
    typedef logic [12:0] sample_t;
    typedef logic [NUM_CHANNELS-1:0] channel_mask_t;
    localparam channel_mask_t FIRST_CHANNEL = channel_mask_t'(1);
    localparam channel_mask_t LAST_CHANNEL  = FIRST_CHANNEL << (NUM_CHANNELS - 1);

    logic clk = 1'b0;
    logic rst_n = 1'b1;
    channel_mask_t fifo_valid = '0;
    channel_mask_t fifo_pop;
    logic [NUM_CHANNELS-1:0][12:0] fifo_data = '0;
    logic [NUM_CHANNELS-1:0][7:0] channel_tid = '0;

    logic [31:0] tdata;
    logic [7:0] tid;
    logic tvalid;
    logic tready = 1'b0;
    logic tlast;

    // Модель FIFO следует ожидаемым извлечениям, независимо от fifo_pop DUT.
    sample_t queue_data [NUM_CHANNELS][FIFO_DEPTH];
    int fifo_level [NUM_CHANNELS];
    int next_priority;
    int out_channel;
    int transfers;
    logic [31:0] expected_data;
    logic [7:0] expected_tid;

    always #10 clk = ~clk;

    tdl_rx_axis_arbiter #(.NUM_CHANNELS(NUM_CHANNELS)) dut (
        .clk               (clk),
        .rst_n             (rst_n),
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

    task automatic check_axis;
        if (tvalid !== (out_channel >= 0) || tlast !== 1'b0)
            $fatal(1, "N=%0d: tvalid=%b tlast=%b, expected %b/0",
                   NUM_CHANNELS, tvalid, tlast, out_channel >= 0);
        if (out_channel >= 0 && {tdata, tid} !== {expected_data, expected_tid})
            $fatal(1, "N=%0d: channel %0d data/TID=%08h/%02h, expected %08h/%02h",
                   NUM_CHANNELS, out_channel, tdata, tid, expected_data, expected_tid);
    endtask

    // Записи FIFO и TID принимаются на том же фронте, что извлечение и передача.
    task automatic cycle(
        input bit ready,
        input channel_mask_t push = '0,
        input sample_t base_sample = '0,
        input channel_mask_t clear = '0,
        input channel_mask_t tid_write = '0,
        input logic [7:0] new_tid = '0
    );
        channel_mask_t expected_pop;
        int idx;

        tready = ready;
        for (int i = 0; i < NUM_CHANNELS; i++) begin
            fifo_valid[i] = (fifo_level[i] != 0) && !clear[i];
            fifo_data[i]  = fifo_valid[i] ? queue_data[i][0] : 'x;
        end

        @(posedge clk);
        check_axis();

        if (out_channel >= 0 && ready) begin
            next_priority = (out_channel + 1) % NUM_CHANNELS;
            out_channel   = -1;
            transfers++;
        end

        expected_pop = '0;
        for (int offset = 0; offset < NUM_CHANNELS; offset++) begin
            idx = (next_priority + offset) % NUM_CHANNELS;
            if (out_channel < 0 && fifo_level[idx] != 0 && !clear[idx]) begin
                out_channel       = idx;
                expected_data     = {19'b0, queue_data[idx][0]};
                expected_tid      = channel_tid[idx];
                expected_pop[idx] = 1'b1;
            end
        end
        if (fifo_pop !== expected_pop)
            $fatal(1, "N=%0d: fifo_pop=%b, expected %b", NUM_CHANNELS, fifo_pop, expected_pop);

        for (int i = 0; i < NUM_CHANNELS; i++) begin
            if (clear[i]) begin
                fifo_level[i] = 0;
            end
            else begin
                if (expected_pop[i]) begin
                    fifo_level[i]--;
                    for (int j = 0; j < fifo_level[i]; j++) begin
                        queue_data[i][j] = queue_data[i][j+1];
                    end
                end
                if (push[i]) begin
                    if (fifo_level[i] == FIFO_DEPTH)
                        $fatal(1, "N=%0d: testbench overflowed FIFO %0d", NUM_CHANNELS, i);
                    queue_data[i][fifo_level[i]] = base_sample + sample_t'(i << 8);
                    fifo_level[i]++;
                end
            end
            if (tid_write[i]) begin
                channel_tid[i] <= new_tid;
            end
        end

        @(negedge clk);
        check_axis();
    endtask

    task automatic hard_reset;
        // Принудительно выставляем доступность FIFO и tready во время сброса.
        fifo_valid = '1;
        tready = 1'b1;
        #2 rst_n = 1'b0;
        #1;
        if ({tvalid, tlast, fifo_pop} !== '0)
            $fatal(1, "N=%0d: active AXI output or FIFO pop during reset", NUM_CHANNELS);

        repeat (2) @(negedge clk);
        fifo_valid = '0;
        tready = 1'b0;
        for (int i = 0; i < NUM_CHANNELS; i++) begin
            fifo_level[i] = 0;
            channel_tid[i] = 8'(i);
        end
        out_channel = -1;
        next_priority = 0;
        transfers = 0;
        rst_n = 1'b1;
    endtask

    initial begin : run_tests
        int before_test;
        channel_mask_t mask;

        done = 1'b0;
        hard_reset();

        // Загрузка при tready=0, запись TID на фронте извлечения и три обхода без пауз.
        cycle(0, '1, 13'h10C8);
        cycle(0, '1, 13'h1C80, '0, FIRST_CHANNEL, 8'h20);
        cycle(0, '1, 13'h0481);
        for (int i = 0; i < 3 * NUM_CHANNELS; i++) begin
            cycle(1);
            if (transfers != i + 1)
                $fatal(1, "N=%0d: unexpected AXI bubble in continuous traffic", NUM_CHANNELS);
        end
        cycle(1);

        // Все сочетания доступных каналов, в том числе с одинаковыми TID.
        cycle(1, '0, '0, '0, '1, 8'h55);
        for (int bits = 1; bits < (1 << NUM_CHANNELS); bits++) begin
            mask = channel_mask_t'(bits);
            before_test = transfers;
            cycle(1, mask, 13'(bits));
            repeat ($countones(mask) + 1) cycle(1);
            if (transfers != before_test + $countones(mask))
                $fatal(1, "N=%0d: lost word for FIFO mask %b", NUM_CHANNELS, mask);
        end

        // Очистка FIFO и изменение TID во время паузы сохраняют уже загруженное слово.
        before_test = transfers;
        cycle(0, LAST_CHANNEL, 13'h0331);
        cycle(0, LAST_CHANNEL, 13'h0332, '0, LAST_CHANNEL, 8'hFE);
        cycle(0, ~LAST_CHANNEL, 13'h0333, LAST_CHANNEL);
        repeat (5) cycle(0);
        repeat (NUM_CHANNELS) cycle(1);
        if (transfers != before_test + NUM_CHANNELS)
            $fatal(1, "N=%0d: channel reset removed loaded data or left stale FIFO data", NUM_CHANNELS);

        // На фронте сброса одного канала остальные FIFO доступны для замены слова.
        before_test = transfers;
        cycle(0, LAST_CHANNEL, 13'h0381);
        cycle(0, '1, 13'h0382);
        cycle(1, '0, '0, LAST_CHANNEL);
        repeat (NUM_CHANNELS) cycle(1);
        if (transfers != before_test + NUM_CHANNELS)
            $fatal(1, "N=%0d: channel reset affected the other FIFOs", NUM_CHANNELS);

        // При глобальной очистке принять выставленное слово и пропустить новые извлечения.
        before_test = transfers;
        cycle(0, '1, 13'h0441);
        cycle(0, '1, 13'h0442);
        cycle(1, '0, '0, '1);
        cycle(1);
        if (transfers != before_test + 1)
            $fatal(1, "N=%0d: global reset removed loaded data or left stale FIFO data", NUM_CHANNELS);

        // Полное FIFO одновременно отдаёт старую голову и принимает новое измерение.
        before_test = transfers;
        for (int i = 0; i <= FIFO_DEPTH; i++) begin
            cycle(0, LAST_CHANNEL, 13'h0550 + sample_t'(i));
        end
        if (fifo_level[NUM_CHANNELS-1] != FIFO_DEPTH)
            $fatal(1, "N=%0d: expected a full FIFO behind the stalled output", NUM_CHANNELS);
        cycle(1, LAST_CHANNEL, 13'h057F);
        repeat (FIFO_DEPTH + 1) cycle(1);
        if (transfers != before_test + FIFO_DEPTH + 2)
            $fatal(1, "N=%0d: wrong transfer count during FIFO replacement", NUM_CHANNELS);

        cycle(0, '1, 13'h0661);
        cycle(0);
        hard_reset();
        cycle(1, '1, 13'h0662);
        repeat (NUM_CHANNELS + 1) cycle(1);
        if (transfers != NUM_CHANNELS)
            $fatal(1, "N=%0d: incorrect transfers after hardware reset", NUM_CHANNELS);

        done = 1'b1;
    end
endmodule

module tdl_rx_axis_arbiter_tb_top;
    logic [3:0] done;

    for (genvar n = 1; n <= 4; n++) begin : gen_test
        tdl_rx_axis_arbiter_test #(.NUM_CHANNELS(n)) test_n (.done(done[n-1]));
    end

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
