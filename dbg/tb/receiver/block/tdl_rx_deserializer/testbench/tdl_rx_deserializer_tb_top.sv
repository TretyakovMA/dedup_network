module tdl_rx_deserializer_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    import tdl_tx_pkg::*;
    localparam logic [31:0] RAW          = 32'h4010_C8F2;
    localparam logic [31:0] SYNC         = 32'h26B0_C852;
    localparam logic [31:0] REFRESH_SYNC = 32'h06B0_C811;
    localparam logic [31:0] KEY          = 32'h0000_CD64;
    localparam logic [12:0] SAMPLE      = 13'h10C8;

    // Порядок битов в маске: CRC_ERR, FRAME_LOST, инвалидация словаря.
    localparam logic [2:0] SHORT_CRC_ERROR = 3'b100;
    localparam logic [2:0] LONG_CRC_ERROR  = 3'b101;
    localparam logic [2:0] BAD_HEADER      = 3'b011;
    localparam logic [2:0] LOST_ON_CRC     = 3'b111;

    bit clk;
    logic rst_n = 1'b1;
    logic ch_soft_reset = 1'b0;
    logic bit_valid = 1'b0, bit_data = 1'b0, bit_ready;
    logic frame_lost_next;
    logic frame_valid, frame_ready = 1'b0;
    frame_t frame_type;
    logic [7:0] frame_key;
    logic [12:0] frame_data;
    logic [1:0] ch_fsm_state;
    logic crc_err_event, frame_lost_event, dict_invalidate;
    bit expect_lost;

    always #10ns clk = ~clk;

    tdl_rx_deserializer dut (
        .clk, .rst_n, .ch_soft_reset, .bit_valid, .bit_data, .bit_ready, .frame_lost_next,
        .frame_valid, .frame_ready, .frame_type, .frame_key, .frame_data,
        .ch_fsm_state, .crc_err_event, .frame_lost_event, .dict_invalidate
    );

    task automatic cycle(
        input bit valid = 1'b0,
        input bit value = 1'b0,
        input logic [2:0] events = '0,
        input bit ready = 1'b1,
        input bit take_frame = 1'b0,
        input bit soft_reset = 1'b0
    );
        @(negedge clk);
        bit_valid     = valid;
        bit_data      = value;
        frame_ready   = take_frame;
        ch_soft_reset = soft_reset;
        @(posedge clk);
        if (bit_ready !== ready || {crc_err_event, frame_lost_event, dict_invalidate} !== events ||
            frame_lost_next !== (!soft_reset && (expect_lost || events[1])))
            $fatal(1, "At %0t: ready=%b events=%b%b%b lost_next=%b, expected %b/%b/%b",
                   $time, bit_ready, crc_err_event, frame_lost_event, dict_invalidate, frame_lost_next,
                   ready, events, !soft_reset && (expect_lost || events[1]));
        if (soft_reset && frame_valid !== 1'b0)
            $fatal(1, "Descriptor visible on the soft-reset edge");
        expect_lost = !soft_reset && (expect_lost || events[1]);
        #1ns;
    endtask

    task automatic check_state(input logic [1:0] expected_state);
        if (ch_fsm_state !== expected_state)
            $fatal(1, "At %0t: state=%b, expected %b", $time, ch_fsm_state, expected_state);
    endtask

    task automatic check_descriptor(input frame_t kind, input logic [7:0] key, input logic [12:0] data);
        check_state(2'b01);
        if (frame_valid !== 1'b1 || {frame_type, frame_key, frame_data} !== {kind, key, data})
            $fatal(1, "At %0t: valid/type/key/data=%b/%b/%h/%h, expected 1/%b/%h/%h",
                   $time, frame_valid, frame_type, frame_key, frame_data, kind, key, data);
    endtask

    task automatic send_frame(
        input logic [31:0] word,
        input int length,
        input logic [2:0] last_events = '0,
        input bit pause_bits = 1'b0
    );
        for (int pos = 0; pos < length; pos++) begin
            if (pause_bits && (pos == 1 || pos == 4 || pos == length-1)) begin
                repeat (5) cycle(.value(~word[length-1-pos]));
                check_state(2'b01);
            end
            cycle(1, word[length-1-pos], (pos == length-1) ? last_events : '0);
            if ((pos != length-1 || last_events != '0) && frame_valid !== 1'b0)
                $fatal(1, "Unexpected descriptor at bit %0d of %h", pos, word);
        end
    endtask

    task automatic take_descriptor(input frame_t kind, input logic [7:0] key, input logic [12:0] data);
        check_descriptor(kind, key, data);
        // Новый бит может ждать перед десериализатором даже на фронте подтверждения кадра.
        cycle(.valid(1), .value(1), .ready(0), .take_frame(1));
        if (frame_valid !== 1'b0) $fatal(1, "Descriptor remained valid after handshake");
    endtask

    task automatic reset_lost;
        check_state(2'b11);
        repeat (5) cycle(.valid(1), .value(1), .ready(0), .take_frame(1));
        if (frame_valid !== 1'b0) $fatal(1, "Lost decoder produced a descriptor");
        cycle(.valid(1), .ready(0), .take_frame(1), .soft_reset(1));
        cycle();
        check_state(2'b00);
    endtask

    initial begin
        #1ns rst_n = 1'b0;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        cycle();
        check_state(2'b00);

        send_frame(SYNC, 32, '0, 1);
        repeat (6) begin
            check_descriptor(FRAME_SYNC, 8'h35, SAMPLE);
            cycle(.valid(1), .value(1), .ready(0));
        end
        take_descriptor(FRAME_SYNC, 8'h35, SAMPLE);
        send_frame(KEY, 16, '0, 1);
        take_descriptor(FRAME_KEY, 8'h35, '0);
        send_frame(REFRESH_SYNC, 32);
        take_descriptor(FRAME_REFRESH_SYNC, 8'h35, SAMPLE);
        send_frame(RAW, 32);
        take_descriptor(FRAME_RAW, '0, SAMPLE);
        send_frame(32'h0000_E00B, 16);
        take_descriptor(FRAME_KEY, 8'h80, '0);
        send_frame(32'h0000_C021, 16);
        take_descriptor(FRAME_KEY, '0, '0);

        // CRC-6 обычного KEY не инвалидирует словарь, CRC-8 инвалидирует весь словарь.
        send_frame(KEY ^ 32'h1, 16, SHORT_CRC_ERROR);
        send_frame(RAW ^ 32'h1, 32, LONG_CRC_ERROR);
        send_frame(SYNC ^ 32'h80, 32, LONG_CRC_ERROR);
        send_frame(REFRESH_SYNC ^ 32'h02, 32, LONG_CRC_ERROR);
        send_frame(KEY, 16);
        take_descriptor(FRAME_KEY, 8'h35, '0);

        cycle(1, 1);
        cycle(1, 0, BAD_HEADER);
        reset_lost();
        for (int pos = 2; pos <= 10; pos++) begin
            for (int i = 0; i < pos; i++) cycle(1, RAW[31-i]);
            cycle(1, 1, BAD_HEADER);
            reset_lost();
        end
        for (int i = 0; i < 32; i++) begin
            send_frame(32'h0000_C000 | 32'(i), 16, LOST_ON_CRC);
            reset_lost();
        end

        // Сброс на последнем бите потенциально опасного KEY подавляет оба события.
        for (int pos = 0; pos < 15; pos++) cycle(1, (pos < 2));
        cycle(.valid(1), .ready(0), .soft_reset(1));
        if (frame_valid !== 1'b0) $fatal(1, "Soft reset produced a descriptor");
        send_frame(SYNC, 32);
        check_descriptor(FRAME_SYNC, 8'h35, SAMPLE);
        cycle(.valid(1), .ready(0), .take_frame(1), .soft_reset(1));
        send_frame(REFRESH_SYNC, 32);
        check_descriptor(FRAME_REFRESH_SYNC, 8'h35, SAMPLE);

        // Аппаратный сброс отменяет удерживаемый кадр до следующего фронта clk.
        @(negedge clk);
        rst_n = 1'b0;
        bit_valid = 1'b0;
        #1ns;
        if ({bit_ready, frame_valid, frame_lost_next, crc_err_event, frame_lost_event,
             dict_invalidate, ch_fsm_state} !== '0)
            $fatal(1, "Hardware reset did not quiesce the deserializer");
        @(negedge clk);
        rst_n = 1'b1;
        send_frame(RAW, 32);
        take_descriptor(FRAME_RAW, '0, SAMPLE);
        cycle();
        check_state(2'b00);

        $display("All RX deserializer tests passed (TDL v1.6 and CRC).");
        $finish;
    end

    initial begin
        #100us;
        $fatal(1, "RX deserializer test timed out");
    end
endmodule
