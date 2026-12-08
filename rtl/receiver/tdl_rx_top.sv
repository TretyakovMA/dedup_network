`ifndef TDL_RX_TOP
`define TDL_RX_TOP
// Объединяет SDR-каналы, AXI-Stream, регистры RX и управление по iolink.
module tdl_rx_top #(
    parameter  int DATA_WIDTH    = 32,
    parameter  int DICT_SIZE     = 256,
    parameter  int RX_FIFO_DEPTH = 16,
    localparam int NUM_CHANNELS  = rx_global_regs_pkg::NUM_CHANNELS
) (
    input  logic                    clk,
    input  logic                    rst_n,

    input  logic [NUM_CHANNELS-1:0] sdr_clk,
    input  logic [NUM_CHANNELS-1:0] sdr_data,
    output logic [NUM_CHANNELS-1:0] sdr_ready,

    output logic [DATA_WIDTH-1:0]   m_axis_out_tdata,
    output logic [7:0]              m_axis_out_tid,
    output logic                    m_axis_out_tvalid,
    input  logic                    m_axis_out_tready,
    output logic                    m_axis_out_tlast,

    input  logic                    iolink_rx_val,
    input  logic [31:0]             iolink_rx_data,
    output logic                    iolink_rx_rdy,
    output logic                    iolink_tx_val,
    output logic [31:0]             iolink_tx_data,
    input  logic                    iolink_tx_rdy
);

    localparam int COMMIT_COUNT_WIDTH = $clog2(NUM_CHANNELS + 1);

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

    logic [NUM_CHANNELS-1:0]                  channel_en;
    logic [NUM_CHANNELS-1:0][7:0]             channel_tid;
    logic [NUM_CHANNELS-1:0][DATA_WIDTH-1:0] fifo_data;
    logic [NUM_CHANNELS-1:0]                  fifo_valid;
    logic [NUM_CHANNELS-1:0]                  fifo_pop;
    logic [NUM_CHANNELS-1:0]                  word_commit;
    logic [COMMIT_COUNT_WIDTH-1:0]           commit_count;
    logic [31:0]                              cnt_total_decoded_q;

    logic [NUM_CHANNELS-1:0]       key_oor_en;
    logic [NUM_CHANNELS-1:0]       fifo_ovf_en;
    logic [NUM_CHANNELS-1:0]       key_oor_stat;
    logic [NUM_CHANNELS-1:0]       fifo_ovf_stat;
    logic [NUM_CHANNELS-1:0]       key_oor_event;
    logic [NUM_CHANNELS-1:0]       fifo_ovf_event;
    logic [NUM_CHANNELS-1:0]       key_irq_pending;
    logic [NUM_CHANNELS-1:0]       fifo_irq_pending;
    logic [NUM_CHANNELS-1:0]       key_irq_event;
    logic [NUM_CHANNELS-1:0]       fifo_irq_event;
    logic [NUM_CHANNELS-1:0]       key_irq_seen_q;
    logic [NUM_CHANNELS-1:0]       fifo_irq_seen_q;
    logic [NUM_CHANNELS-1:0][31:0] channel_msi_vector;

    logic        msi_req_valid;
    logic        msi_req_ready;
    logic [7:0]  msi_req_id;
    logic [31:0] msi_req_addr;
    logic [31:0] msi_req_data;
    logic        msi_sent;
    logic        msi_resp_valid;
    logic [7:0]  msi_resp_id;
    logic [3:0]  msi_resp_status;

    assign key_irq_pending  = key_oor_stat & key_oor_en;
    assign fifo_irq_pending = fifo_ovf_stat & fifo_ovf_en;
    assign key_irq_event    = key_oor_event & key_oor_en;
    assign fifo_irq_event   = fifo_ovf_event & fifo_ovf_en;

    // Импульс hwset учитывает новое событие и снятие маски с сохранённой причины.
    // Уже выставленный уровень канального флага не мешает глобальной очистке W1C.
    always_comb begin
        global_hw_in.RX_GLOBAL_STATUS.any_irq_pending.next = |(key_irq_pending | fifo_irq_pending);
        global_hw_in.RX_GLOBAL_STATUS.any_fifo_ovf.next    = |fifo_ovf_stat;
        global_hw_in.RX_INT_STATUS.any_channel_irq_stat.hwset =
            |(key_irq_event | fifo_irq_event |
              (key_irq_pending & ~key_irq_seen_q) | (fifo_irq_pending & ~fifo_irq_seen_q));
        global_hw_in.RX_INT_STATUS.arb_error_stat.hwset = 1'b0;
        global_hw_in.CNT_TOTAL_DECODED.value.next = cnt_total_decoded_q;
    end

    always_comb begin
        commit_count = '0;
        for (int i = 0; i < NUM_CHANNELS; i++) begin
            commit_count = commit_count + COMMIT_COUNT_WIDTH'(word_commit[i]);
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_irq_seen_q      <= '0;
            fifo_irq_seen_q     <= '0;
            cnt_total_decoded_q <= '0;
        end
        else begin
            key_irq_seen_q      <= key_irq_pending | key_irq_event;
            fifo_irq_seen_q     <= fifo_irq_pending | fifo_irq_event;
            cnt_total_decoded_q <= cnt_total_decoded_q + 32'(commit_count);
        end
    end

    rx_global_regs u_global_regs (
        .clk,
        .arst_n               (rst_n),
        .s_cpuif_req          (cpuif_req[0]),
        .s_cpuif_req_is_wr    (cpuif_req_is_wr),
        .s_cpuif_addr         (cpuif_addr),
        .s_cpuif_wr_data      (cpuif_wr_data),
        .s_cpuif_wr_biten     (cpuif_wr_biten),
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
        logic        ch_en;
        logic        rx_fifo_full;
        logic        key_out_of_range;
        logic [1:0]  ch_fsm_state;
        logic        sync_active;
        logic [6:0]  occupied_entries_scaled;
        logic        dict_full;
        logic [31:0] cnt_ch_decoded;
        logic [31:0] cnt_ch_desync;

        assign channel_en[i] = global_hw_out.RX_GLOBAL_CTRL.rx_en.value &&
                               global_hw_out.RX_ACTIVE_CH_MASK.ch_enable_mask.value[i] && ch_en;

        tdl_rx_channel #(
            .DATA_WIDTH    (DATA_WIDTH),
            .DICT_SIZE     (DICT_SIZE),
            .RX_FIFO_DEPTH (RX_FIFO_DEPTH)
        ) u_channel (
            .clk,
            .rst_n,
            .channel_en (channel_en[i]),
            .sdr_clk    (sdr_clk[i]),
            .sdr_data   (sdr_data[i]),
            .sdr_ready  (sdr_ready[i]),
            .fifo_data  (fifo_data[i]),
            .fifo_valid (fifo_valid[i]),
            .fifo_pop   (fifo_pop[i]),
            .word_commit(word_commit[i]),
            .rx_fifo_full,
            .key_out_of_range,
            .ch_fsm_state,
            .sync_active,
            .key_oor_event (key_oor_event[i]),
            .fifo_ovf_event(fifo_ovf_event[i]),
            .occupied_entries_scaled,
            .dict_full,
            .cnt_ch_decoded,
            .cnt_ch_desync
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
            .rx_fifo_full,
            .key_out_of_range,
            .ch_fsm_state,
            .sync_active,
            .key_oor_event        (key_oor_event[i]),
            .fifo_ovf_event       (fifo_ovf_event[i]),
            .occupied_entries_scaled,
            .dict_full,
            .cnt_ch_decoded,
            .cnt_ch_desync,
            .ch_en,
            .key_oor_en           (key_oor_en[i]),
            .fifo_ovf_en          (fifo_ovf_en[i]),
            .key_oor_stat         (key_oor_stat[i]),
            .fifo_ovf_stat        (fifo_ovf_stat[i]),
            .tid                  (channel_tid[i]),
            .msi_vector           (channel_msi_vector[i])
        );
    end

    tdl_rx_axis_arbiter #(
        .NUM_CHANNELS (NUM_CHANNELS),
        .DATA_WIDTH   (DATA_WIDTH)
    ) u_axis_arbiter (
        .clk,
        .rst_n,
        .channel_en,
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
        .msi_req_id,
        .msi_req_addr,
        .msi_req_data,
        .msi_sent,
        .msi_resp_valid,
        .msi_resp_id,
        .msi_resp_status
    );

    tdl_rx_msi #(.NUM_CHANNELS(NUM_CHANNELS)) u_msi (
        .clk,
        .rst_n,
        .msi_en             (global_hw_out.RX_GLOBAL_CTRL.msi_en.value),
        .any_channel_irq_en (global_hw_out.RX_INT_ENABLE.any_channel_irq_en.value),
        .key_oor_en,
        .fifo_ovf_en,
        .key_oor_stat,
        .fifo_ovf_stat,
        .msi_target_addr    (global_hw_out.RX_MSI_ADDR.msi_target_addr.value),
        .channel_msi_vector,
        .msi_req_valid,
        .msi_req_ready,
        .msi_req_id,
        .msi_req_addr,
        .msi_req_data,
        .msi_sent,
        .msi_resp_valid,
        .msi_resp_id,
        .msi_resp_status
    );

endmodule
`endif
