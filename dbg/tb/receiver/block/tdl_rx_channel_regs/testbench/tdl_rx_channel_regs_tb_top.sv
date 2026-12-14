module tdl_rx_channel_regs_unit #(
    parameter logic [7:0] CH_INDEX = 0
) (
    input bit clk,
    output bit done
);
    timeunit 1ns;
    timeprecision 1ps;

    bit rst_n, req, wr, bit_arrival;
    logic [5:0] addr;
    logic [31:0] wr_data, wr_mask, rd_data;
    logic rd_ack, rd_err, wr_ack, wr_err, stall_rd, stall_wr;
    logic [1:0] state = '0;
    logic [3:0] events = '0, int_enable, int_status;
    logic [7:0] tid;
    logic [31:0] vector;
    logic soft_reset, flush, clr_counters;

    tdl_rx_channel_regs #(.CH_INDEX(CH_INDEX)) dut (
        .clk, .rst_n, .s_cpuif_req(req), .s_cpuif_req_is_wr(wr), .s_cpuif_addr(addr),
        .s_cpuif_wr_data(wr_data), .s_cpuif_wr_biten(wr_mask),
        .s_cpuif_req_stall_rd(stall_rd), .s_cpuif_req_stall_wr(stall_wr),
        .s_cpuif_rd_ack(rd_ack), .s_cpuif_rd_err(rd_err), .s_cpuif_rd_data(rd_data),
        .s_cpuif_wr_ack(wr_ack), .s_cpuif_wr_err(wr_err),
        .bit_arrival, .fifo_empty(1'b0), .fifo_full(1'b1), .ch_fsm_state(state),
        .fifo_level(7'd64), .valid_entries(9'd256),
        .crc_err_event(events[0]), .key_oor_event(events[1]),
        .invalid_key_event(events[2]), .frame_lost_event(events[3]),
        .cnt_ch_decoded(32'hF000_0001), .cnt_ch_dropped(32'd2),
        .cnt_ch_crc_errors(32'd3), .cnt_ch_invalid_key(32'd4),
        .ch_soft_reset(soft_reset), .flush_ch_dict(flush), .clr_ch_counters(clr_counters),
        .ch_int_enable(int_enable), .ch_int_status(int_status), .tid, .msi_vector(vector)
    );

    task automatic read_reg(input logic [5:0] address, input logic [31:0] expected,
                            input bit error = 0);
        @(negedge clk);
        req = 1;
        wr = 0;
        addr = address;
        @(posedge clk);
        if ({rd_ack, rd_err, stall_rd} !== {1'b1, error, 1'b0} || rd_data !== expected)
            $fatal(1, "%m read %h: data=%h expected=%h, ack=%b error=%b", addr, rd_data, expected, rd_ack, rd_err);
        @(negedge clk);
        req = 0;
    endtask

    task automatic write_reg(
        input logic [5:0] address,
        input logic [31:0] value,
        input logic [31:0] mask = '1,
        input logic [2:0] commands = '0,
        input bit error = 0,
        input logic [3:0] concurrent_events = '0
    );
        @(negedge clk);
        req = 1;
        wr = 1;
        addr = address;
        wr_data = value;
        wr_mask = mask;
        events = concurrent_events;
        @(posedge clk);
        if ({wr_ack, wr_err, stall_wr} !== {1'b1, error, 1'b0} ||
            {clr_counters, flush, soft_reset} !== commands)
            $fatal(1, "%m write %h: ack=%b err=%b commands=%b%b%b, expected err=%b commands=%b",
                   addr, wr_ack, wr_err, clr_counters, flush, soft_reset, error, commands);
        @(negedge clk);
        req = 0;
        events = '0;
        #1ns;
        if ({clr_counters, flush, soft_reset} !== '0) $fatal(1, "%m repeated command");
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1;
        read_reg(6'h10, 32'(CH_INDEX));
        read_reg(6'h14, 32'(CH_INDEX));
        read_reg(6'h00, 0);
        read_reg(6'h04, 32'h0100_4002);
        read_reg(6'h18, 32'hF000_0001);
        read_reg(6'h1C, 2);
        read_reg(6'h20, 3);
        read_reg(6'h24, 4);
        read_reg(6'h28, 0, 1);
        write_reg(6'h05, '1, '1, '0, 1);
        write_reg(6'h04, '1);
        read_reg(6'h04, 32'h0100_4002);
        write_reg(6'h10, 32'hAA80_0052, 32'h0000_FF00);
        read_reg(6'h10, 32'(CH_INDEX));
        write_reg(6'h10, 32'hAA80_0052, 32'h0000_00FF);
        write_reg(6'h14, 32'h1122_3344);
        write_reg(6'h14, 32'h0000_AA00, 32'h0000_FF00);
        read_reg(6'h10, 32'h52);
        read_reg(6'h14, 32'h1122_AA44);
        write_reg(6'h08, 32'h9, 32'hFF, '0, 0, 4'h9);
        read_reg(6'h0C, 32'h9);
        write_reg(6'h0C, 32'h9, 32'hFF, '0, 0, 4'h1);
        read_reg(6'h0C, 1);

        bit_arrival = 1;
        write_reg(6'h00, 6, 32'hFF, 3'b000, 1);
        write_reg(6'h00, 6, 32'hFF00);
        bit_arrival = 0;
        write_reg(6'h00, 6, 32'hFF, 3'b110);
        state = 2'b01;
        write_reg(6'h00, 6, 32'hFF, 3'b000, 1);
        state = 2'b11;
        write_reg(6'h00, 7, 32'hFF, 3'b101);
        if ({int_enable, int_status, tid, vector} !== {4'h9, 4'h1, 8'h52, 32'h1122_AA44})
            $fatal(1, "%m command modified CSR settings or interrupt flags");
        read_reg(6'h00, 0);
        done = 1;
    end
endmodule

module tdl_rx_channel_regs_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    localparam int N = rx_global_regs_pkg::NUM_CHANNELS;
    localparam logic [31:0] CH0 = 32'h0100;
    localparam logic [31:0] CH1 = 32'h0140;
    localparam logic [31:0] SYNC = 32'h26B0_C852;
    localparam logic [31:0] KEY  = 32'h0000_CD64;

    bit clk;
    bit rst_n;
    logic [N-1:0] sdr_clk = '0, sdr_data = '0, sdr_ready;
    logic [31:0] tdata, rx_data = '0, tx_data;
    logic [7:0] tid;
    bit tready, rx_val, tx_rdy;
    logic tvalid, tlast, rx_rdy, tx_val;
    int local_resets;
    wire [3:0] unit_done;

    always #10ns clk = ~clk;
    for (genvar i = 0; i < 4; i++) begin : gen_units
        tdl_rx_channel_regs_unit #(.CH_INDEX(8'(i))) unit_bank (.clk, .done(unit_done[i]));
    end

    tdl_rx_top #(.RX_FIFO_DEPTH(8)) dut (
        .clk, .rst_n, .sdr_clk, .sdr_data, .sdr_ready,
        .m_axis_out_tdata(tdata), .m_axis_out_tid(tid), .m_axis_out_tvalid(tvalid),
        .m_axis_out_tready(tready), .m_axis_out_tlast(tlast),
        .iolink_rx_val(rx_val), .iolink_rx_data(rx_data), .iolink_rx_rdy(rx_rdy),
        .iolink_tx_val(tx_val), .iolink_tx_data(tx_data), .iolink_tx_rdy(tx_rdy)
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            local_resets <= 0;
        end
        else if (dut.gen_channel[0].ch_soft_reset) begin
            if (!rx_val || !rx_rdy) $fatal(1, "Local reset missed the write-data handshake");
            local_resets <= local_resets + 1;
        end
    end

    task automatic send_word(input logic [31:0] data);
        @(negedge clk);
        rx_val = 1;
        rx_data = data;
        do @(posedge clk); while (!rx_rdy);
        @(negedge clk);
        rx_val = 0;
    endtask

    task automatic receive_word(input logic [31:0] expected);
        @(negedge clk);
        while (!tx_val) @(negedge clk);
        repeat (2) @(negedge clk);
        tx_rdy = 1;
        @(posedge clk);
        if (!tx_val || tx_data !== expected)
            $fatal(1, "iolink response=%h expected=%h", tx_data, expected);
        @(negedge clk);
        tx_rdy = 0;
    endtask

    task automatic read_csr(input logic [31:0] addr, expected);
        send_word(32'h1120_0F00);
        send_word(addr);
        receive_word(32'h8121_0F00);
        receive_word(expected);
    endtask

    task automatic write_csr(input logic [31:0] addr, value,
                             input logic [3:0] be = 4'h1, status = 0,
                             input bit posted = 0);
        send_word({posted ? 4'h3 : 4'h2, 8'h13, 4'h1, 4'h0, be, 8'h0});
        send_word(addr);
        send_word(value);
        if (!posted) receive_word({4'h9, 8'h13, 4'h0, status, 12'h0});
    endtask

    task automatic frame_bits(input int ch, input logic [31:0] data, input int bits);
        for (int i = bits-1; i >= 0; i--) begin
            @(negedge clk);
            #3ns sdr_data[ch] = data[i];
            #40ns sdr_clk[ch] = 1;
            #40ns sdr_clk[ch] = 0;
        end
        repeat (6) @(negedge clk);
    endtask

    task automatic take_axis(input logic [31:0] data, input logic [7:0] id);
        @(negedge clk);
        tready = 1;
        @(posedge clk);
        if ({tvalid, tlast, tid, tdata} !== {2'b10, id, data})
            $fatal(1, "Unexpected AXI word %h with TID %h", tdata, tid);
        @(negedge clk);
        tready = 0;
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1;
        read_csr(CH0 + 4, 1);
        write_csr(32'h0C, 3);
        write_csr(32'h00, 1);
        write_csr(CH0 + 'h08, 'hF);
        write_csr(CH0 + 'h10, 'h40);
        write_csr(CH0 + 'h14, 'h1122_3344, 'hF);

        frame_bits(0, SYNC, 32);
        frame_bits(0, KEY, 16);
        frame_bits(1, SYNC, 32);
        frame_bits(0, KEY ^ 32'h1, 16);
        read_csr(CH0 + 4, 'h0001_0100);
        read_csr(CH1 + 4, 'h0001_0100);
        read_csr(CH0 + 'h0C, 1);

        // Записи без ответа и замаскированные команды не меняют состояние канала.
        write_csr(CH0, 1, .posted(1));
        write_csr(CH0, 1, .be(2));
        read_csr(CH0 + 4, 'h0001_0100);
        if (local_resets != 0) $fatal(1, "A prohibited write reset the channel");

        frame_bits(0, 32'h4, 4); // Начало RAW; после сброса продолжение этого кадра отменено.
        read_csr(CH0 + 4, 'h0001_0104);
        write_csr(CH0, 6, .status(2));
        read_csr(CH0 + 'h1C, 1);
        write_csr(CH0, 1);
        if (local_resets != 1) $fatal(1, "CH_SOFT_RESET was not issued exactly once");
        read_csr(CH0 + 4, 1);
        read_csr(CH1 + 4, 'h0001_0100);
        read_csr(CH0 + 'h08, 'hF);
        read_csr(CH0 + 'h0C, 1);
        read_csr(CH0 + 'h10, 'h40);
        read_csr(CH0 + 'h14, 'h1122_3344);
        read_csr(CH0 + 'h18, 2);
        read_csr(CH0 + 'h1C, 1);
        read_csr(CH0 + 'h20, 1);
        read_csr(32'h14, 0);
        take_axis('h10C8, 'h40);
        take_axis('h10C8, 'h01);
        read_csr(32'h14, 2);

        // CRC-6 с подозрением на потерю границы даёт два флага и одно отбрасывание.
        frame_bits(0, 32'hC000, 16);
        read_csr(CH0 + 4, 'h0D);
        read_csr(CH0 + 'h0C, 9);
        read_csr(CH0 + 'h1C, 2);
        read_csr(CH0 + 'h20, 2);
        write_csr(CH0, 7);
        read_csr(CH0 + 4, 1);
        read_csr(CH0 + 'h0C, 9);
        read_csr(CH0 + 'h18, 0);
        read_csr(CH0 + 'h1C, 0);
        read_csr(CH0 + 'h20, 0);
        read_csr(32'h14, 2);

        frame_bits(0, SYNC, 32);
        frame_bits(0, KEY, 16);
        read_csr(CH0 + 4, 'h0001_0100);
        write_csr(CH0, 2);
        read_csr(CH0 + 4, 'h0000_0100);
        write_csr(32'h04, 3);
        read_csr(CH0 + 4, 1);
        read_csr(CH1 + 4, 1);
        read_csr(CH0 + 'h18, 0);
        read_csr(CH1 + 'h18, 0);
        read_csr(32'h14, 0);
        take_axis('h10C8, 'h40);
        read_csr(32'h14, 1);

        wait (&unit_done);
        $display("All RX channel CSR tests passed (bank and iolink-to-channel reset).");
        $finish;
    end
    initial begin
        #200us;
        $fatal(1, "RX channel CSR tests timed out");
    end
endmodule
