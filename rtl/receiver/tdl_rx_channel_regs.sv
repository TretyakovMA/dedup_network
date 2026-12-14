`ifndef TDL_RX_CHANNEL_REGS
`define TDL_RX_CHANNEL_REGS
module tdl_rx_channel_regs #(
    parameter logic [7:0] CH_INDEX = 8'd0
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        s_cpuif_req,
    input  logic        s_cpuif_req_is_wr,
    input  logic [5:0]  s_cpuif_addr,
    input  logic [31:0] s_cpuif_wr_data,
    input  logic [31:0] s_cpuif_wr_biten,
    output logic        s_cpuif_req_stall_wr,
    output logic        s_cpuif_req_stall_rd,
    output logic        s_cpuif_rd_ack,
    output logic        s_cpuif_rd_err,
    output logic [31:0] s_cpuif_rd_data,
    output logic        s_cpuif_wr_ack,
    output logic        s_cpuif_wr_err,

    input  logic        bit_arrival,
    input  logic        fifo_empty,
    input  logic        fifo_full,
    input  logic [1:0]  ch_fsm_state,
    input  logic [6:0]  fifo_level,
    input  logic [8:0]  valid_entries,
    input  logic        crc_err_event,
    input  logic        key_oor_event,
    input  logic        invalid_key_event,
    input  logic        frame_lost_event,
    input  logic [31:0] cnt_ch_decoded,
    input  logic [31:0] cnt_ch_dropped,
    input  logic [31:0] cnt_ch_crc_errors,
    input  logic [31:0] cnt_ch_invalid_key,

    output logic        ch_soft_reset,
    output logic        flush_ch_dict,
    output logic        clr_ch_counters,
    output logic [3:0]  ch_int_enable,
    output logic [3:0]  ch_int_status,
    output logic [7:0]  tid,
    output logic [31:0] msi_vector
);
    rx_channel_regs_core_pkg::rx_channel_regs__in_t  hwif_in;
    rx_channel_regs_core_pkg::rx_channel_regs__out_t hwif_out;

    logic tid_write;
    logic msi_vector_write;
    logic [7:0] tid_write_mask;
    logic [31:0] msi_vector_write_mask;
    logic core_wr_err;
    logic cmd_addr, cmd_write, reject_cmd;
    logic [2:0] cmd;

    // Команда действует на фронте приёма записи вместе со снимком входного состояния.
    assign cmd_addr = (s_cpuif_addr == 6'h00);
    assign cmd_write = rst_n && s_cpuif_req && s_cpuif_req_is_wr && !s_cpuif_req_stall_wr && cmd_addr;
    assign cmd = cmd_write ? (s_cpuif_wr_data[2:0] & s_cpuif_wr_biten[2:0]) : '0;
    assign reject_cmd = cmd[1] && !cmd[0] && ((ch_fsm_state != 2'b00) || bit_arrival);
    assign ch_soft_reset   = cmd[0];
    assign flush_ch_dict   = cmd[1] && !cmd[0] && !reject_cmd;
    assign clr_ch_counters = cmd[2] && !reject_cmd;
    assign s_cpuif_wr_err  = core_wr_err || reject_cmd;

    assign ch_int_enable = {hwif_out.CH_INT_ENABLE.frame_lost_en.value,
                            hwif_out.CH_INT_ENABLE.invalid_key_en.value,
                            hwif_out.CH_INT_ENABLE.key_oor_en.value,
                            hwif_out.CH_INT_ENABLE.crc_err_en.value};
    assign ch_int_status = {hwif_out.CH_INT_STATUS.frame_lost_stat.value,
                            hwif_out.CH_INT_STATUS.invalid_key_stat.value,
                            hwif_out.CH_INT_STATUS.key_oor_stat.value,
                            hwif_out.CH_INT_STATUS.crc_err_stat.value};

    assign tid_write = hwif_out.CH_TID_CFG.req && hwif_out.CH_TID_CFG.req_is_wr;
    assign msi_vector_write = hwif_out.CH_MSI_VECTOR.req && hwif_out.CH_MSI_VECTOR.req_is_wr;
    assign tid_write_mask = hwif_out.CH_TID_CFG.wr_biten.tid_val;
    assign msi_vector_write_mask = hwif_out.CH_MSI_VECTOR.wr_biten.msi_data_payload;

    // Внешние регистры отвечают в такт запроса. Запись учитывает маску CPUIF.
    always_comb begin
        hwif_in.CH_TID_CFG.rd_ack = hwif_out.CH_TID_CFG.req && !hwif_out.CH_TID_CFG.req_is_wr;
        hwif_in.CH_TID_CFG.rd_data = {24'd0, tid};
        hwif_in.CH_TID_CFG.wr_ack = tid_write;
        hwif_in.CH_MSI_VECTOR.rd_ack = hwif_out.CH_MSI_VECTOR.req && !hwif_out.CH_MSI_VECTOR.req_is_wr;
        hwif_in.CH_MSI_VECTOR.rd_data.msi_data_payload = msi_vector;
        hwif_in.CH_MSI_VECTOR.wr_ack = msi_vector_write;

        hwif_in.CH_STATUS.fifo_empty.next = fifo_empty;
        hwif_in.CH_STATUS.fifo_full.next = fifo_full;
        hwif_in.CH_STATUS.ch_fsm_state.next = ch_fsm_state;
        hwif_in.CH_STATUS.fifo_level.next = fifo_level;
        hwif_in.CH_STATUS.valid_entries.next = valid_entries;
        hwif_in.CH_INT_STATUS.crc_err_stat.hwset = crc_err_event;
        hwif_in.CH_INT_STATUS.key_oor_stat.hwset = key_oor_event;
        hwif_in.CH_INT_STATUS.invalid_key_stat.hwset = invalid_key_event;
        hwif_in.CH_INT_STATUS.frame_lost_stat.hwset = frame_lost_event;
        hwif_in.CNT_CH_DECODED.value.next = cnt_ch_decoded;
        hwif_in.CNT_CH_DROPPED.value.next = cnt_ch_dropped;
        hwif_in.CNT_CH_CRC_ERRORS.value.next = cnt_ch_crc_errors;
        hwif_in.CNT_CH_INVALID_KEY.value.next = cnt_ch_invalid_key;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tid        <= CH_INDEX;
            msi_vector <= {24'd0, CH_INDEX};
        end else begin
            if (tid_write) begin
                tid <= (tid & ~tid_write_mask) |
                       (hwif_out.CH_TID_CFG.wr_data.tid_val & tid_write_mask);
            end
            if (msi_vector_write) begin
                msi_vector <= (msi_vector & ~msi_vector_write_mask) |
                              (hwif_out.CH_MSI_VECTOR.wr_data.msi_data_payload & msi_vector_write_mask);
            end
        end
    end

    rx_channel_regs_core u_regs (
        .clk,
        .arst_n (rst_n),
        .s_cpuif_req (rst_n && s_cpuif_req),
        .s_cpuif_req_is_wr,
        .s_cpuif_addr,
        .s_cpuif_wr_data,
        .s_cpuif_wr_biten (cmd_addr ? 32'b0 : s_cpuif_wr_biten),
        .s_cpuif_req_stall_wr,
        .s_cpuif_req_stall_rd,
        .s_cpuif_rd_ack,
        .s_cpuif_rd_err,
        .s_cpuif_rd_data,
        .s_cpuif_wr_ack,
        .s_cpuif_wr_err (core_wr_err),
        .hwif_in,
        .hwif_out
    );
endmodule
`endif
