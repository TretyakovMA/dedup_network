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
    typedef logic [NUM_CHANNELS-1:0] channel_mask_t;

    localparam word_t GLOBAL_CTRL = 32'h00;
    localparam word_t MSI_ADDR    = 32'h08;
    localparam word_t RX_INT_EN   = 32'h0C;
    localparam word_t CH0_INT_EN  = 32'h0108;
    localparam word_t CH0_INT_ST  = 32'h010C;
    localparam word_t CH0_VECTOR  = 32'h0114;
    localparam word_t CH1_INT_EN  = 32'h0148;
    localparam word_t CH1_INT_ST  = 32'h014C;
    localparam word_t CH2_INT_EN  = 32'h0188;
    localparam word_t CH2_INT_ST  = 32'h018C;
    localparam word_t KEY_CAUSE   = 32'h2;
    localparam word_t BOTH_CAUSES = 32'hA;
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
    channel_mask_t key_oor_event = '0;
    channel_mask_t fifo_ovf_event = '0;
    channel_mask_t key_oor_en;
    channel_mask_t fifo_ovf_en;
    channel_mask_t key_oor_stat;
    channel_mask_t fifo_ovf_stat;
    logic [NUM_CHANNELS-1:0][31:0] channel_msi_vector;

    logic msi_req_valid;
    logic msi_req_ready;
    id_t msi_req_id;
    word_t msi_req_addr;
    word_t msi_req_data;
    logic msi_sent;
    logic msi_resp_valid;
    id_t msi_resp_id;
    logic [3:0] msi_resp_status;
    int msi_accepted;
    int msi_sent_count;

    always #10 clk = ~clk;

    tdl_rx_msi #(.NUM_CHANNELS(NUM_CHANNELS)) dut (
        .clk, .rst_n,
        .msi_en             (global_hw_out.RX_GLOBAL_CTRL.msi_en.value),
        .any_channel_irq_en (global_hw_out.RX_INT_ENABLE.any_channel_irq_en.value),
        .key_oor_en, .fifo_ovf_en, .key_oor_stat, .fifo_ovf_stat,
        .msi_target_addr    (global_hw_out.RX_MSI_ADDR.msi_target_addr.value),
        .channel_msi_vector,
        .msi_req_valid, .msi_req_ready, .msi_req_id, .msi_req_addr, .msi_req_data,
        .msi_sent, .msi_resp_valid, .msi_resp_id, .msi_resp_status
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
        .msi_req_valid, .msi_req_ready, .msi_req_id, .msi_req_addr, .msi_req_data,
        .msi_sent, .msi_resp_valid, .msi_resp_id, .msi_resp_status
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
            .rx_fifo_full          (1'b0),
            .key_out_of_range       (1'b0),
            .ch_fsm_state           (2'b00),
            .sync_active            (1'b0),
            .key_oor_event          (key_oor_event[i]),
            .fifo_ovf_event         (fifo_ovf_event[i]),
            .occupied_entries_scaled(7'd0),
            .dict_full             (1'b0),
            .cnt_ch_decoded         (32'd0),
            .cnt_ch_desync          (32'd0),
            .ch_en(), .tid(),
            .key_oor_en             (key_oor_en[i]),
            .fifo_ovf_en            (fifo_ovf_en[i]),
            .key_oor_stat           (key_oor_stat[i]),
            .fifo_ovf_stat          (fifo_ovf_stat[i]),
            .msi_vector            (channel_msi_vector[i])
        );
    end

    always @(posedge clk) begin : monitor
        logic was_req_stalled;
        logic [71:0] held_req;
        logic was_tx_stalled;
        word_t held_tx_word;

        if (!rst_n) begin
            was_req_stalled = 1'b0;
            was_tx_stalled  = 1'b0;
            msi_accepted    = 0;
            msi_sent_count  = 0;
        end
        else begin
            if (was_req_stalled && ({msi_req_valid, msi_req_id, msi_req_addr, msi_req_data} !== {1'b1, held_req}))
                $fatal(1, "MSI descriptor changed while iolink was busy");
            was_req_stalled = msi_req_valid && !msi_req_ready;
            held_req = {msi_req_id, msi_req_addr, msi_req_data};

            if (was_tx_stalled && ({tx_val, tx_data} !== {1'b1, held_tx_word}))
                $fatal(1, "MSI or CSR output changed during iolink stall");
            was_tx_stalled = tx_val && !tx_rdy;
            held_tx_word = tx_data;

            if (msi_req_valid && msi_req_ready) msi_accepted++;
            if (msi_sent) msi_sent_count++;
        end
    end

    function automatic word_t header(input logic [3:0] op, input id_t id, input logic [3:0] size,
                                     input logic [3:0] status = 4'd0, input logic [3:0] be = 4'd0);
        return {op, id, size, status, be, 8'd0};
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

    task automatic send_read(input id_t id, input word_t addr);
        send_word(header(READ_REQ, id, 4'd0));
        send_word(addr);
    endtask

    task automatic pulse_events(input channel_mask_t key, input channel_mask_t overflow = '0);
        @(negedge clk);
        key_oor_event  = key;
        fifo_ovf_event = overflow;
        @(negedge clk);
        key_oor_event  = '0;
        fifo_ovf_event = '0;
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

    task automatic expect_msi(input id_t id, input word_t addr, input word_t data);
        expect_word(header(WRITE_REQ, id, 4'd1, 4'd0, 4'hF));
        expect_word(addr);
        expect_word(data, 1'b1);
    endtask

    task automatic expect_quiet;
        repeat (6) begin
            @(negedge clk);
            if ({tx_val, msi_req_valid, msi_sent} !== '0)
                $fatal(1, "Unexpected packet or duplicate MSI request, tag=%02h, tx_data=%08h", msi_req_id, tx_data);
        end
    endtask

    initial begin : run_tests
        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        pulse_events(3'b001, 3'b001);
        expect_quiet();
        send_read(8'h10, CH0_INT_ST);
        expect_word(header(READ_RESP, 8'h10, 4'd1));
        expect_word(BOTH_CAUSES);

        write_reg(CH0_INT_EN, KEY_CAUSE);
        write_reg(CH1_INT_EN, BOTH_CAUSES);
        write_reg(CH2_INT_EN, KEY_CAUSE);
        write_reg(RX_INT_EN, 32'h1);
        expect_quiet();
        write_reg(RX_INT_EN, 32'h0);
        write_reg(GLOBAL_CTRL, 32'h8);
        expect_quiet();

        // Задержанный ответ CSR удерживает msi_req_ready. MSI фиксирует старый адрес и вектор.
        send_read(8'h11, MSI_ADDR);
        await_tx();
        write_reg(RX_INT_EN, 32'h1);
        do @(negedge clk); while (!msi_req_valid);
        if (msi_req_ready || {msi_req_id, msi_req_addr, msi_req_data} !== {8'h00, INITIAL_ADDR, 32'd0})
            $fatal(1, "First MSI did not wait with the original CSR values");
        write_reg(MSI_ADDR, UPDATED_ADDR);
        write_reg(CH0_VECTOR, UPDATED_VECTOR);

        // Два канала выставляют причины одновременно. Канал 1 маскируется уже после постановки в очередь.
        pulse_events(3'b110, 3'b010);
        repeat (3) @(negedge clk);
        write_reg(CH1_INT_EN, 32'd0);
        write_reg(CH0_INT_ST, KEY_CAUSE);
        pulse_events(3'b001);

        expect_word(header(READ_RESP, 8'h11, 4'd1));
        expect_word(INITIAL_ADDR);
        expect_word(header(WRITE_REQ, 8'h00, 4'd1, 4'd0, 4'hF));
        expect_word(INITIAL_ADDR);
        send_word(header(WRITE_RESP, 8'h00, 4'd0)); // До приёма вектора ответ не завершает запрос.
        expect_word(32'd0, 1'b1);
        expect_quiet();
        send_word(header(WRITE_RESP, 8'hFE, 4'd0));
        expect_quiet();
        if (msi_accepted != 1 || msi_sent_count != 1) $fatal(1, "MSI advanced before the matching response");

        send_read(8'h12, CH0_INT_ST);
        expect_word(header(READ_RESP, 8'h12, 4'd1));
        expect_word(BOTH_CAUSES);
        send_word(header(WRITE_RESP, 8'h00, 4'd0));

        // Обход пропускает замаскированный канал 1 и после канала 2 возвращается к нулю.
        expect_word(header(WRITE_REQ, 8'h01, 4'd1, 4'd0, 4'hF));
        expect_word(UPDATED_ADDR);
        write_reg(CH1_INT_EN, BOTH_CAUSES);

        // WRITE_RESP на том же фронте, что и приём последнего слова, также допустим.
        await_tx();
        rx_data = header(WRITE_RESP, 8'h01, 4'd0);
        rx_val = 1'b1;
        tx_rdy = 1'b1;
        @(posedge clk);
        if ({rx_rdy, msi_resp_valid, tx_val, msi_sent, tx_data} !== {4'b1111, 32'd2})
            $fatal(1, "Expected simultaneous last-word transfer and WRITE_RESP");
        @(negedge clk);
        rx_val = 1'b0;
        tx_rdy = 1'b0;

        expect_msi(8'h02, UPDATED_ADDR, UPDATED_VECTOR);
        send_word(header(WRITE_RESP, 8'h02, 4'd0, 4'd2));
        expect_msi(8'h03, UPDATED_ADDR, 32'd1);
        send_word(header(WRITE_RESP, 8'h03, 4'd0));
        expect_quiet();
        if (msi_accepted != 4 || msi_sent_count != 4) $fatal(1, "A channel event was duplicated or lost");

        // Изменение масок не переотправляет уже обслуженный флаг. Вторая причина ещё не обслужена.
        write_reg(GLOBAL_CTRL, 32'd0);
        write_reg(CH0_INT_EN, 32'd0);
        write_reg(CH0_INT_EN, KEY_CAUSE);
        write_reg(GLOBAL_CTRL, 32'h8);
        expect_quiet();
        write_reg(CH0_INT_EN, BOTH_CAUSES);
        expect_msi(8'h04, UPDATED_ADDR, UPDATED_VECTOR);
        send_word(header(WRITE_RESP, 8'h04, 4'd0));
        expect_quiet();
        if (msi_accepted != 5 || msi_sent_count != 5) $fatal(1, "FIFO overflow notification did not complete");

        // Сброс прерывает текущую передачу и очищает ожидающие уведомления и счётчик тегов.
        write_reg(CH2_INT_ST, KEY_CAUSE);
        pulse_events(3'b100);
        await_tx();
        write_reg(CH1_INT_ST, BOTH_CAUSES);
        pulse_events(3'b010);
        repeat (3) @(negedge clk);
        rst_n = 1'b0;
        #1;
        if ({msi_req_valid, tx_val, msi_sent} !== '0) $fatal(1, "MSI active during reset");
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        write_reg(GLOBAL_CTRL, 32'h8);
        write_reg(RX_INT_EN, 32'h1);
        write_reg(CH0_INT_EN, KEY_CAUSE);
        write_reg(CH1_INT_EN, BOTH_CAUSES);
        write_reg(CH2_INT_EN, KEY_CAUSE);
        expect_quiet();
        pulse_events(3'b100);
        expect_msi(8'h00, INITIAL_ADDR, 32'd2);
        send_word(header(WRITE_RESP, 8'h00, 4'd0));
        expect_quiet();
        if (msi_accepted != 1 || msi_sent_count != 1) $fatal(1, "Stale MSI survived reset");

        $display("All RX MSI tests passed.");
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "RX MSI test timed out");
    end
endmodule
