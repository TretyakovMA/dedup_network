`timescale 1ns/1ns

module tdl_rx_iolink_tb_top;

    localparam int NUM_CHANNELS = 3;
    localparam logic [3:0] READ_REQ     = 4'h1;
    localparam logic [3:0] WRITE_REQ    = 4'h2;
    localparam logic [3:0] POSTED_WRITE = 4'h3;
    localparam logic [3:0] READ_RESP    = 4'h8;
    localparam logic [3:0] WRITE_RESP   = 4'h9;
    localparam logic [3:0] OKAY         = 4'h0;
    localparam logic [3:0] DECERR       = 4'h1;
    typedef logic [31:0] word_t;
    typedef logic [7:0] id_t;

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
    word_t decoded_count = 32'h1122_3344;
    rx_global_regs_pkg::rx_global_regs__in_t global_hw_in;
    logic [NUM_CHANNELS-1:0] key_oor_event = '0;
    logic [NUM_CHANNELS-1:0] key_oor_stat;

    logic msi_req_valid = 1'b0;
    logic msi_req_ready;
    id_t msi_req_id = '0;
    word_t msi_req_addr = '0;
    word_t msi_req_data = '0;
    logic msi_sent;
    logic msi_resp_valid;
    id_t msi_resp_id;
    logic [3:0] msi_resp_status;
    int msi_accepted;
    int msi_sent_count;
    int msi_resp_count;
    logic [11:0] last_msi_resp;
    int bank_accesses [NUM_CHANNELS+1];

    always #10 clk = ~clk;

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
        .msi_req_valid, .msi_req_ready, .msi_req_id, .msi_req_addr, .msi_req_data,
        .msi_sent, .msi_resp_valid, .msi_resp_id, .msi_resp_status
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
        global_hw_in.CNT_TOTAL_DECODED.value.next = decoded_count;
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
            .rx_fifo_full        (1'b0),
            .key_out_of_range    (1'b0),
            .ch_fsm_state        (2'b00),
            .sync_active         (1'b0),
            .key_oor_event       (key_oor_event[i]),
            .fifo_ovf_event      (1'b0),
            .occupied_entries_scaled(7'd0),
            .dict_full           (1'b0),
            .cnt_ch_decoded      (32'd0),
            .cnt_ch_desync       (32'd0),
            .ch_en(), .key_oor_en(), .fifo_ovf_en(), .key_oor_stat(key_oor_stat[i]),
            .fifo_ovf_stat(), .tid(), .msi_vector()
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
            msi_accepted     = 0;
            msi_sent_count   = 0;
            msi_resp_count   = 0;
            last_msi_resp    = '0;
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

            if (msi_req_valid && msi_req_ready) msi_accepted++;
            if (msi_sent) msi_sent_count++;
            if (msi_resp_valid) begin
                msi_resp_count++;
                last_msi_resp = {msi_resp_id, msi_resp_status};
            end
        end
    end

    function automatic word_t header(input logic [3:0] op, input id_t id, input logic [3:0] size,
                                     input logic [3:0] status, input logic [3:0] be = 4'd0);
        return {op, id, size, status, be, 8'd0};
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

    initial begin : run_tests
        int accesses_before;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        // Запрос удерживается при stall. Даже в это время можно принять подтверждение MSI.
        global_stall_rd = 1'b1;
        global_delay_ack = 1'b1;
        send_read(8'h12, 32'h001C);
        send_word(header(WRITE_RESP, 8'hBC, 4'd0, 4'd2));
        if (msi_resp_count != 1 || last_msi_resp !== 12'hBC2 || bank_accesses[0] != 0)
            $fatal(1, "MSI response lost or global read accepted during stall");
        global_stall_rd = 1'b0;
        await_tx();
        decoded_count = 32'hAABB_CCDD;
        expect_read(8'h12, 32'h1122_3344);
        if (bank_accesses[0] != 1) $fatal(1, "Delayed read requested more than once");

        global_stall_wr = 1'b1;
        send_write(WRITE_REQ, 8'h13, 32'h0008, 32'h1122_3344, 4'b0101);
        repeat (4) @(negedge clk);
        if (bank_accesses[0] != 1 || tx_val) $fatal(1, "Global write advanced during stall");
        global_stall_wr = 1'b0;
        expect_word(header(WRITE_RESP, 8'h13, 4'd0, OKAY));
        if (bank_accesses[0] != 2) $fatal(1, "Delayed write requested more than once");
        global_delay_ack = 1'b0;
        send_read(8'h14, 32'h0008);
        expect_read(8'h14, 32'hFE22_0044);

        // Канальное окно 2, относительный адрес 0x10 и подтверждение в такт запроса.
        send_write(WRITE_REQ, 8'h21, 32'h0190, 32'hABCD_EF7E, 4'h1);
        expect_word(header(WRITE_RESP, 8'h21, 4'd0, OKAY));
        send_read(8'h22, 32'h0190);
        expect_read(8'h22, 32'h0000_007E);
        send_read(8'h23, 32'h0110);
        expect_read(8'h23, 32'h0000_0000);
        if (bank_accesses[3] != 2 || bank_accesses[2] != 0 || bank_accesses[1] != 1)
            $fatal(1, "Incorrect channel routing or repeated CPUIF request");

        key_oor_event[2] = 1'b1;
        @(negedge clk);
        key_oor_event[2] = 1'b0;
        send_write(POSTED_WRITE, 8'h24, 32'h018C, 32'h0000_0002, 4'h2);
        expect_no_response();
        if (key_oor_stat[2] !== 1'b1) $fatal(1, "W1C ignored the byte mask");
        send_write(POSTED_WRITE, 8'h25, 32'h018C, 32'h0000_0002, 4'h1);
        expect_no_response();
        send_read(8'h26, 32'h018C);
        expect_read(8'h26, 32'h0000_0000);

        accesses_before = bank_accesses[0] + bank_accesses[1] + bank_accesses[2] + bank_accesses[3];
        send_read(8'h31, 32'h0001_001C);
        expect_read(8'h31, '0, DECERR);
        send_write(WRITE_REQ, 8'h32, 32'h0191, '1, 4'hF);
        expect_word(header(WRITE_RESP, 8'h32, 4'd0, DECERR));
        send_read(8'h33, 32'h01D0);
        expect_read(8'h33, '0, DECERR);
        send_write(POSTED_WRITE, 8'h34, 32'h0001_0190, '1, 4'hF);
        expect_no_response();
        send_word(header(WRITE_REQ, 8'h35, 4'd2, OKAY, 4'hF));
        send_word(32'h0190);
        send_word(header(WRITE_RESP, 8'hFE, 4'd0, OKAY));
        send_word('1);
        expect_word(header(WRITE_RESP, 8'h35, 4'd0, DECERR));
        if ((bank_accesses[0] + bank_accesses[1] + bank_accesses[2] + bank_accesses[3]) != accesses_before ||
            msi_resp_count != 1)
            $fatal(1, "Invalid access reached a bank or a data word was decoded as MSI acknowledgement");
        send_read(8'h36, 32'h00FC);
        expect_read(8'h36, '0, DECERR);
        send_write(WRITE_REQ, 8'h37, 32'h01BC, '1, 4'hF);
        expect_word(header(WRITE_RESP, 8'h37, 4'd0, DECERR));

        // CSR уже выставлен, пока ещё один ответ и MSI ожидают общей границы пакета.
        send_read(8'h40, 32'h001C);
        await_tx();
        send_read(8'h41, 32'h0190);
        repeat (3) @(negedge clk);
        msi_req_valid = 1'b1;
        msi_req_id    = 8'hA0;
        msi_req_addr  = 32'hFEE0_0000;
        msi_req_data  = 32'h3141_5926;
        expect_word(header(READ_RESP, 8'h40, 4'd1, OKAY), 4);
        expect_word(32'hAABB_CCDD, 4);
        do @(negedge clk); while (msi_accepted != 1);

        // Поля следующего дескриптора не изменяют ни одного слова текущей MSI-записи.
        msi_req_id   = 8'hA1;
        msi_req_addr = 32'hFEE0_0010;
        msi_req_data = 32'h0000_0002;
        expect_word(header(WRITE_REQ, 8'hA0, 4'd1, OKAY, 4'hF), 3);
        expect_word(32'hFEE0_0000, 5);
        expect_word(32'h3141_5926, 4, 1'b1);
        expect_read(8'h41, 32'h0000_007E);
        do @(negedge clk); while (msi_accepted != 2);
        msi_req_valid = 1'b0;

        send_word(header(WRITE_RESP, 8'hA0, 4'd0, OKAY));
        if (msi_resp_count != 2 || last_msi_resp !== 12'hA00)
            $fatal(1, "MSI acknowledgement not forwarded during output stall");
        expect_word(header(WRITE_REQ, 8'hA1, 4'd1, OKAY, 4'hF));
        expect_word(32'hFEE0_0010);
        expect_word(32'h0000_0002, 2, 1'b1);
        if (msi_sent_count != 2) $fatal(1, "Expected one msi_sent pulse per completed packet");

        send_read(8'h42, 32'h0008);
        expect_read(8'h42, 32'hFE22_0044);
        send_word(header(WRITE_RESP, 8'hA1, 4'd0, DECERR));
        if (msi_resp_count != 3 || last_msi_resp !== 12'hA11)
            $fatal(1, "MSI error response not forwarded after CSR access");
        expect_no_response();

        // Сброс посреди входного запроса и до рукопожатия выставленного ответа.
        send_read(8'h50, 32'h001C);
        await_tx();
        send_word(header(WRITE_REQ, 8'h51, 4'd1, OKAY, 4'hF));
        send_word(32'h0190);
        rst_n = 1'b0;
        #1;
        if ({tx_val, rx_rdy, msi_req_ready, bank_req} !== '0)
            $fatal(1, "Link remained active during reset");
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        expect_no_response();
        send_read(8'h52, 32'h0190);
        expect_read(8'h52, 32'h0000_0002);
        if (bank_accesses[3] != 1) $fatal(1, "Partial write survived reset");

        $display("All RX iolink tests passed.");
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "RX iolink test timed out");
    end
endmodule
