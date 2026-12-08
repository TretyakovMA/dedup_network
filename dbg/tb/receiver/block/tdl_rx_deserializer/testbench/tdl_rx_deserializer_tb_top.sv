`timescale 1ns/1ns

module tdl_rx_deserializer_tb_top;

    import tdl_tx_pkg::*;

    typedef struct packed {
        frame_t      kind;
        logic [7:0]  key;
        logic [31:0] data;
    } frame_desc_t;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic channel_en = 1'b0;
    logic [15:0] sdr_clk_div = 16'd0;
    logic desc_valid = 1'b0;
    logic desc_ready;
    frame_desc_t tx_desc = '{FRAME_RAW, 8'd0, 32'd0};
    logic sdr_data;
    logic sdr_clk;
    logic sdr_ready;
    logic frame_valid;
    logic frame_ready = 1'b0;
    logic [1:0] frame_type;
    logic [7:0] frame_key;
    logic [31:0] frame_data;

    frame_desc_t expected_frames[$];
    int bits_seen;
    int received_frames;

    always #10 clk = ~clk;

    tdl_tx_serializer source (
        .clk             (clk),
        .rst_n           (rst_n),
        .tx_en           (1'b1),
        .sdr_clk_div     (sdr_clk_div),
        .busy            (),
        .frame_done      (),
        .frame_done_type (),
        .desc_valid      (desc_valid),
        .desc_ready      (desc_ready),
        .desc_type       (tx_desc.kind),
        .desc_key        (tx_desc.key),
        .desc_data       (tx_desc.data),
        .sdr_data        (sdr_data),
        .sdr_clk         (sdr_clk),
        .sdr_ready       (sdr_ready)
    );

    tdl_rx_deserializer dut (
        .clk         (clk),
        .rst_n       (rst_n),
        .channel_en  (channel_en),
        .sdr_clk     (sdr_clk),
        .sdr_data    (sdr_data),
        .sdr_ready   (sdr_ready),
        .frame_valid (frame_valid),
        .frame_ready (frame_ready),
        .frame_type  (frame_type),
        .frame_key   (frame_key),
        .frame_data  (frame_data),
        .frame_busy  ()
    );

    function automatic int frame_bits(input frame_t kind);
        case (kind)
            FRAME_RAW:  return 40;
            FRAME_KEY:  return 16;
            FRAME_SYNC: return 48;
            default:    return 0;
        endcase
    endfunction

    // Очередь сверяет принятые TX и выданные RX дескрипторы по порядку.
    // Счётчик подъёмов задаёт точный такт выставления frame_valid для каждого кадра.
    always @(posedge clk) begin : scoreboard
        frame_desc_t expected_frame;
        logic expected_valid;
        logic previous_sdr_clk;

        if (!rst_n) begin
            expected_frames.delete();
            expected_valid   = 1'b0;
            previous_sdr_clk = 1'b0;
            bits_seen        = 0;
            received_frames  = 0;
        end
        else begin
            if (desc_valid && desc_ready) begin
                expected_frame = tx_desc;
                if (tx_desc.kind == FRAME_RAW) expected_frame.key = 8'd0;
                if (tx_desc.kind == FRAME_KEY) expected_frame.data = 32'd0;
                expected_frames.push_back(expected_frame);
            end

            if (sdr_clk && !previous_sdr_clk) begin
                if (expected_valid || (expected_frames.size() == 0))
                    $fatal(1, "Unexpected SDR rise with no space or no pending descriptor");
                expected_frame = expected_frames[0];
                bits_seen++;
                if (bits_seen == frame_bits(expected_frame.kind)) begin
                    bits_seen = 0;
                    expected_valid = 1'b1;
                end
            end
            else if (expected_valid && frame_ready) begin
                expected_frame = expected_frames.pop_front();
                expected_valid = 1'b0;
                received_frames++;
            end
            previous_sdr_clk = sdr_clk;

            // Проверяем выходы после обновления регистров RX на этом фронте.
            #1;
            if (frame_valid !== expected_valid)
                $fatal(1, "frame_valid=%b, expected %b after %0d bits",
                       frame_valid, expected_valid, bits_seen);
            if (sdr_ready !== (channel_en && !expected_valid))
                $fatal(1, "Incorrect sdr_ready with channel_en=%b frame_valid=%b", channel_en, frame_valid);
            if (expected_valid) begin
                expected_frame = expected_frames[0];
                if ({frame_type, frame_key, frame_data} !== expected_frame)
                    $fatal(1, "Expected type=%b key=%02h data=%08h, got type=%b key=%02h data=%08h",
                           expected_frame.kind, expected_frame.key, expected_frame.data,
                           frame_type, frame_key, frame_data);
            end
        end
    end

    task automatic reset_link;
        @(negedge clk);
        rst_n       = 1'b0;
        channel_en  = 1'b0;
        frame_ready = 1'b0;
        repeat (2) @(negedge clk);
        if ({sdr_ready, frame_valid} !== 2'b00)
            $fatal(1, "Reset did not clear sdr_ready and frame_valid");
        rst_n       = 1'b1;
        channel_en  = 1'b1;
        frame_ready = 1'b1;
    endtask

    task automatic send_frame(input frame_t kind, input logic [7:0] key,
                              input logic [31:0] data, input logic [15:0] divider);
        @(negedge clk);
        tx_desc     = '{kind, key, data};
        sdr_clk_div = divider;
        desc_valid  = 1'b1;
        do @(posedge clk); while (!desc_ready);
        @(negedge clk);
        desc_valid = 1'b0;
    endtask

    task automatic wait_received(input int count);
        wait (received_frames == count);
        @(negedge clk);
    endtask

    initial begin : run_tests
        reset_link();

        // Соседние кадры с минимальным делителем и значениями заголовков в данных.
        send_frame(FRAME_RAW,  8'hFF, 32'hA1_B2_C3_81, 16'd0);
        send_frame(FRAME_SYNC, 8'hC3, 32'h00_80_01_FF, 16'd0);
        send_frame(FRAME_KEY,  8'hB2, 32'h89_AB_CD_EF, 16'd0);
        wait_received(3);

        // Выключаем канал после подъёма на третьем бите D2, до выборки этого бита RX.
        frame_ready = 1'b0;
        send_frame(FRAME_SYNC, 8'hA1, 32'h91_6E_42_C3, 16'd2);
        repeat (27) @(posedge sdr_clk);
        @(negedge clk);
        channel_en = 1'b0;
        repeat (8) @(negedge clk);
        if ((bits_seen != 27) || (sdr_clk !== 1'b0))
            $fatal(1, "SDR did not stop after the in-flight bit");
        channel_en = 1'b1;

        // Готовый SYNC удерживается, пока следующий RAW ждёт на стороне TX.
        send_frame(FRAME_RAW, 8'hFE, 32'h23_45_67_89, 16'd2);
        repeat (10) @(negedge clk);
        if ({frame_valid, sdr_clk} !== 2'b10)
            $fatal(1, "Pending descriptor did not stop the next frame");
        channel_en = 1'b0;
        repeat (4) @(negedge clk);
        frame_ready = 1'b1;
        wait_received(4);
        if ({sdr_ready, sdr_clk} !== 2'b00)
            $fatal(1, "Disabled channel resumed after consuming a descriptor");

        channel_en = 1'b1;
        send_frame(FRAME_KEY, 8'hFF, 32'hA1_B2_C3_00, 16'd2);
        wait_received(6);

        // При делителе 0 последний подъём должен завершить KEY и при снятом разрешении.
        send_frame(FRAME_KEY, 8'h01, 32'hAA_55_00_FF, 16'd0);
        repeat (16) @(posedge sdr_clk);
        @(negedge clk);
        channel_en  = 1'b0;
        frame_ready = 1'b0;
        repeat (4) @(negedge clk);
        if ({frame_valid, sdr_ready, sdr_clk} !== 3'b100)
            $fatal(1, "Final in-flight bit did not complete the frame while disabled");
        frame_ready = 1'b1;
        wait_received(7);

        // Общий сброс отбрасывает частичный кадр и возвращает RX на начало заголовка.
        channel_en = 1'b1;
        send_frame(FRAME_RAW, 8'd0, 32'h12_34_56_78, 16'd0);
        repeat (5) @(posedge sdr_clk);
        reset_link();
        send_frame(FRAME_SYNC, 8'h00, 32'hDE_AD_BE_EF, 16'd0);
        wait_received(1);
        repeat (4) @(negedge clk);

        $display("All deserializer tests passed.");
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "Simulation timeout");
    end

endmodule
