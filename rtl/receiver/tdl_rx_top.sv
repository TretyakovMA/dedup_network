`ifndef TDL_RX_TOP
`define TDL_RX_TOP
// Объединяет SDR-каналы, AXI-Stream, регистры RX и управление по iolink.
module tdl_rx_top #(
    parameter int NUM_CHANNELS    = rx_global_regs_pkg::NUM_CHANNELS,
    parameter int SAMPLE_WIDTH    = tdl_tx_pkg::SAMPLE_WIDTH,
    parameter int AXIS_DATA_WIDTH = 32,
    parameter int DICT_SIZE       = 256,
    parameter int RX_FIFO_DEPTH   = 16,
    parameter int SYS_CLK_HZ      = 50_000_000
) (
    input  logic                       clk,
    input  logic                       rst_n,

    input  logic [NUM_CHANNELS-1:0]    sdr_clk,
    input  logic [NUM_CHANNELS-1:0]    sdr_data,
    output logic [NUM_CHANNELS-1:0]    sdr_ready,

    output logic [AXIS_DATA_WIDTH-1:0] m_axis_out_tdata,
    output logic [7:0]                 m_axis_out_tid,
    output logic                       m_axis_out_tvalid,
    input  logic                       m_axis_out_tready,
    output logic                       m_axis_out_tlast,

    input  logic                       iolink_rx_val,
    input  logic [31:0]                iolink_rx_data,
    output logic                       iolink_rx_rdy,
    output logic                       iolink_tx_val,
    output logic [31:0]                iolink_tx_data,
    input  logic                       iolink_tx_rdy
);

    localparam logic [7:0] RX_GLOBAL_CTRL    = 8'h00;
    localparam logic [7:0] RX_GLOBAL_CMD     = 8'h04;
    localparam logic [7:0] RX_ACTIVE_CH_MASK = 8'h0C;

    rx_global_regs_pkg::rx_global_regs__in_t  global_hw_in;
    rx_global_regs_pkg::rx_global_regs__out_t global_hw_out;

    // Вектор CPUIF начинается с глобального банка, за ним идут банки каналов.
    logic [NUM_CHANNELS:0]        cpuif_req;
    logic                         cpuif_req_is_wr;
    logic [7:0]                   cpuif_addr;
    logic [31:0]                  cpuif_wr_data;
    logic [31:0]                  cpuif_wr_biten;
    logic [NUM_CHANNELS:0]        cpuif_req_stall_rd;
    logic [NUM_CHANNELS:0]        cpuif_req_stall_wr;
    logic [NUM_CHANNELS:0]        cpuif_rd_ack;
    logic [NUM_CHANNELS:0]        cpuif_rd_err;
    logic [NUM_CHANNELS:0][31:0] cpuif_rd_data;
    logic [NUM_CHANNELS:0]        cpuif_wr_ack;
    logic [NUM_CHANNELS:0]        cpuif_wr_err;

    logic [NUM_CHANNELS-1:0][7:0]              channel_tid;
    logic [NUM_CHANNELS-1:0][SAMPLE_WIDTH-1:0] fifo_data;
    logic [NUM_CHANNELS-1:0]                   fifo_valid, fifo_pop;
    logic [NUM_CHANNELS-1:0][3:0]              ch_int_enable, ch_int_status;
    logic [NUM_CHANNELS-1:0]                   ch_frame_lost, ch_fifo_full;
    logic [NUM_CHANNELS-1:0][31:0]             channel_msi_vector;

    logic global_wr_accept, global_cmd_write;
    logic global_soft_reset, clr_global_counters;
    logic rx_en_next;
    logic [NUM_CHANNELS-1:0] ch_mask_next, channel_en_next;
    logic [31:0] cnt_axis_out_q;

    logic        msi_req_valid;
    logic        msi_req_ready;
    logic [31:0] msi_req_addr;
    logic [31:0] msi_req_data;
    logic        msi_sent;

    // Команды действуют на фронте приёма данных. Маскируем их в банке,
    // чтобы его зарегистрированные singlepulse не повторяли действие через такт.
    assign global_wr_accept    = rst_n && cpuif_req[0] && cpuif_req_is_wr && !cpuif_req_stall_wr[0];
    assign global_cmd_write    = global_wr_accept && (cpuif_addr == RX_GLOBAL_CMD);
    assign global_soft_reset   = global_cmd_write && cpuif_wr_biten[0] && cpuif_wr_data[0];
    assign clr_global_counters = global_cmd_write && cpuif_wr_biten[1] && cpuif_wr_data[1];

    // Оба разрешения находятся в байте 0. Вход SDR регистрирует готовность
    // на том же фронте, на котором банк принимает новое значение.
    always_comb begin
        rx_en_next   = global_hw_out.RX_GLOBAL_CTRL.rx_en.value;
        ch_mask_next = global_hw_out.RX_ACTIVE_CH_MASK.ch_enable_mask.value;
        if (global_wr_accept && cpuif_wr_biten[0]) begin
            case (cpuif_addr)
                RX_GLOBAL_CTRL:    rx_en_next   = cpuif_wr_data[0];
                RX_ACTIVE_CH_MASK: ch_mask_next = cpuif_wr_data[NUM_CHANNELS-1:0];
                default: ;
            endcase
        end
    end
    assign channel_en_next = rx_en_next ? ch_mask_next : '0;

    // IRQ_PENDING не зависит от MSI_EN. FRAME_LOST отражает состояние
    // декодера и остаётся активным после очистки флага W1C.
    always_comb begin
        global_hw_in.RX_GLOBAL_STATUS.irq_pending_mask.next = '0;
        global_hw_in.RX_GLOBAL_STATUS.frame_lost_mask.next = 4'(ch_frame_lost);
        global_hw_in.RX_GLOBAL_STATUS.crc_err_mask.next = '0;
        global_hw_in.RX_GLOBAL_STATUS.fifo_full_mask.next = 4'(ch_fifo_full);
        for (int i = 0; i < NUM_CHANNELS; i++) begin
            global_hw_in.RX_GLOBAL_STATUS.irq_pending_mask.next[i] = |(ch_int_enable[i] & ch_int_status[i]);
            global_hw_in.RX_GLOBAL_STATUS.crc_err_mask.next[i] = ch_int_status[i][0];
        end
        global_hw_in.CNT_AXIS_OUT.value.next = cnt_axis_out_q;
    end

    // Уже выставленное слово AXI может быть принято и при программном сбросе.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt_axis_out_q <= '0;
        end
        else if (clr_global_counters) begin
            cnt_axis_out_q <= '0;
        end
        else if (m_axis_out_tvalid && m_axis_out_tready && !(&cnt_axis_out_q)) begin
            cnt_axis_out_q <= cnt_axis_out_q + 32'd1;
        end
    end

    rx_global_regs u_global_regs (
        .clk,
        .arst_n               (rst_n),
        .s_cpuif_req          (cpuif_req[0]),
        .s_cpuif_req_is_wr    (cpuif_req_is_wr),
        .s_cpuif_addr         (cpuif_addr),
        .s_cpuif_wr_data      (cpuif_wr_data),
        .s_cpuif_wr_biten     ((cpuif_addr == RX_GLOBAL_CMD) ? '0 : cpuif_wr_biten),
        .s_cpuif_req_stall_rd (cpuif_req_stall_rd[0]),
        .s_cpuif_req_stall_wr (cpuif_req_stall_wr[0]),
        .s_cpuif_rd_ack       (cpuif_rd_ack[0]),
        .s_cpuif_rd_err       (cpuif_rd_err[0]),
        .s_cpuif_rd_data      (cpuif_rd_data[0]),
        .s_cpuif_wr_ack       (cpuif_wr_ack[0]),
        .s_cpuif_wr_err       (cpuif_wr_err[0]),
        .hwif_in             (global_hw_in),
        .hwif_out            (global_hw_out)
    );

    for (genvar i = 0; i < NUM_CHANNELS; i++) begin : gen_channel
        logic ch_soft_reset, flush_ch_dict, clr_ch_counters;
        logic bit_arrival, fifo_empty;
        logic [1:0] ch_fsm_state;
        logic [6:0] fifo_level;
        logic [8:0] valid_entries;
        logic crc_err_event, key_oor_event, invalid_key_event, frame_lost_event;
        logic [31:0] cnt_ch_decoded, cnt_ch_dropped, cnt_ch_crc_errors, cnt_ch_invalid_key;

        assign ch_frame_lost[i] = (ch_fsm_state == 2'b11);

        tdl_rx_channel #(
            .SAMPLE_WIDTH  (SAMPLE_WIDTH),
            .DICT_SIZE     (DICT_SIZE),
            .RX_FIFO_DEPTH (RX_FIFO_DEPTH)
        ) u_channel (
            .clk,
            .rst_n,
            .channel_en_next (channel_en_next[i]),
            .ch_soft_reset   (ch_soft_reset || global_soft_reset),
            .flush_ch_dict,
            .clr_ch_counters (clr_ch_counters || clr_global_counters),
            .sdr_clk        (sdr_clk[i]),
            .sdr_data       (sdr_data[i]),
            .sdr_ready      (sdr_ready[i]),
            .fifo_data      (fifo_data[i]),
            .fifo_valid     (fifo_valid[i]),
            .fifo_pop       (fifo_pop[i]),
            .word_commit    (),
            .bit_arrival,
            .fifo_empty,
            .fifo_full      (ch_fifo_full[i]),
            .ch_fsm_state,
            .fifo_level,
            .valid_entries,
            .crc_err_event,
            .key_oor_event,
            .invalid_key_event,
            .frame_lost_event,
            .cnt_ch_decoded,
            .cnt_ch_dropped,
            .cnt_ch_crc_errors,
            .cnt_ch_invalid_key
        );

        tdl_rx_channel_regs #(.CH_INDEX(8'(i))) u_channel_regs (
            .clk,
            .rst_n,
            .s_cpuif_req          (cpuif_req[i+1]),
            .s_cpuif_req_is_wr    (cpuif_req_is_wr),
            .s_cpuif_addr         (cpuif_addr[5:0]),
            .s_cpuif_wr_data      (cpuif_wr_data),
            .s_cpuif_wr_biten     (cpuif_wr_biten),
            .s_cpuif_req_stall_rd (cpuif_req_stall_rd[i+1]),
            .s_cpuif_req_stall_wr (cpuif_req_stall_wr[i+1]),
            .s_cpuif_rd_ack       (cpuif_rd_ack[i+1]),
            .s_cpuif_rd_err       (cpuif_rd_err[i+1]),
            .s_cpuif_rd_data      (cpuif_rd_data[i+1]),
            .s_cpuif_wr_ack       (cpuif_wr_ack[i+1]),
            .s_cpuif_wr_err       (cpuif_wr_err[i+1]),
            .bit_arrival,
            .fifo_empty,
            .fifo_full            (ch_fifo_full[i]),
            .ch_fsm_state,
            .fifo_level,
            .valid_entries,
            .crc_err_event,
            .key_oor_event,
            .invalid_key_event,
            .frame_lost_event,
            .cnt_ch_decoded,
            .cnt_ch_dropped,
            .cnt_ch_crc_errors,
            .cnt_ch_invalid_key,
            .ch_soft_reset,
            .flush_ch_dict,
            .clr_ch_counters,
            .ch_int_enable        (ch_int_enable[i]),
            .ch_int_status        (ch_int_status[i]),
            .tid                  (channel_tid[i]),
            .msi_vector           (channel_msi_vector[i])
        );
    end

    tdl_rx_axis_arbiter #(
        .NUM_CHANNELS    (NUM_CHANNELS),
        .SAMPLE_WIDTH    (SAMPLE_WIDTH),
        .AXIS_DATA_WIDTH (AXIS_DATA_WIDTH)
    ) u_axis_arbiter (
        .clk,
        .rst_n,
        .fifo_valid,
        .fifo_data,
        .channel_tid,
        .fifo_pop,
        .m_axis_out_tdata,
        .m_axis_out_tid,
        .m_axis_out_tvalid,
        .m_axis_out_tready,
        .m_axis_out_tlast
    );

    tdl_rx_iolink #(.NUM_CHANNELS(NUM_CHANNELS)) u_iolink (
        .clk,
        .rst_n,
        .iolink_rx_val,
        .iolink_rx_data,
        .iolink_rx_rdy,
        .iolink_tx_val,
        .iolink_tx_data,
        .iolink_tx_rdy,
        .s_cpuif_req          (cpuif_req),
        .s_cpuif_req_is_wr    (cpuif_req_is_wr),
        .s_cpuif_addr         (cpuif_addr),
        .s_cpuif_wr_data      (cpuif_wr_data),
        .s_cpuif_wr_biten     (cpuif_wr_biten),
        .s_cpuif_req_stall_rd (cpuif_req_stall_rd),
        .s_cpuif_req_stall_wr (cpuif_req_stall_wr),
        .s_cpuif_rd_ack       (cpuif_rd_ack),
        .s_cpuif_rd_err       (cpuif_rd_err),
        .s_cpuif_rd_data      (cpuif_rd_data),
        .s_cpuif_wr_ack       (cpuif_wr_ack),
        .s_cpuif_wr_err       (cpuif_wr_err),
        .msi_req_valid,
        .msi_req_ready,
        .msi_req_addr,
        .msi_req_data,
        .msi_sent
    );

    tdl_rx_msi #(.NUM_CHANNELS(NUM_CHANNELS)) u_msi (
        .clk,
        .rst_n,
        .msi_en             (global_hw_out.RX_GLOBAL_CTRL.msi_en.value),
        .ch_int_enable,
        .ch_int_status,
        .msi_target_addr    (global_hw_out.RX_MSI_ADDR.msi_target_addr.value),
        .channel_msi_vector,
        .msi_req_valid,
        .msi_req_ready,
        .msi_req_addr,
        .msi_req_data,
        .msi_sent
    );

`ifndef SYNTHESIS
    initial begin
        assert (NUM_CHANNELS >= 1 && NUM_CHANNELS <= 4)
            else $fatal(1, "tdl_rx_top requires 1 <= NUM_CHANNELS <= 4");
        /*assert (NUM_CHANNELS == rx_global_regs_pkg::NUM_CHANNELS)
            else $fatal(1, "tdl_rx_top NUM_CHANNELS=%0d, generated RX bank has %0d channels",
                        NUM_CHANNELS, rx_global_regs_pkg::NUM_CHANNELS);*/
        assert (SAMPLE_WIDTH == 13 && AXIS_DATA_WIDTH == 32)
            else $fatal(1, "tdl_rx_top requires SAMPLE_WIDTH=13 and AXIS_DATA_WIDTH=32");
        assert (DICT_SIZE >= 2 && DICT_SIZE <= 256)
            else $fatal(1, "tdl_rx_top requires 2 <= DICT_SIZE <= 256");
        assert (RX_FIFO_DEPTH >= 8 && RX_FIFO_DEPTH <= 64)
            else $fatal(1, "tdl_rx_top requires 8 <= RX_FIFO_DEPTH <= 64");
        assert (SYS_CLK_HZ == 50_000_000)
            else $fatal(1, "tdl_rx_top requires SYS_CLK_HZ=50000000");
    end
`endif

endmodule
`endif
