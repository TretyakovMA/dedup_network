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

    input  logic        rx_fifo_full,
    input  logic        key_out_of_range,
    input  logic [1:0]  ch_fsm_state,
    input  logic        sync_active,
    input  logic        key_oor_event,
    input  logic        fifo_ovf_event,
    input  logic [6:0]  occupied_entries_scaled,
    input  logic        dict_full,
    input  logic [31:0] cnt_ch_decoded,
    input  logic [31:0] cnt_ch_desync,

    output logic        ch_en,
    output logic        key_oor_en,
    output logic        fifo_ovf_en,
    output logic        key_oor_stat,
    output logic        fifo_ovf_stat,
    output logic [7:0]  tid,
    output logic [31:0] msi_vector
);
    rx_channel_regs_core_pkg::rx_channel_regs__in_t  hwif_in;
    rx_channel_regs_core_pkg::rx_channel_regs__out_t hwif_out;

    logic tid_write;
    logic msi_vector_write;
    logic [7:0] tid_write_mask;
    logic [31:0] msi_vector_write_mask;

    assign ch_en        = hwif_out.CH_CTRL.ch_en.value;
    assign key_oor_en   = hwif_out.CH_INT_ENABLE.key_oor_en.value;
    assign fifo_ovf_en  = hwif_out.CH_INT_ENABLE.fifo_ovf_en.value;
    assign key_oor_stat = hwif_out.CH_INT_STATUS.key_oor_stat.value;
    assign fifo_ovf_stat = hwif_out.CH_INT_STATUS.fifo_ovf_stat.value;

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

        hwif_in.CH_STATUS.rx_fifo_full.next = rx_fifo_full;
        hwif_in.CH_STATUS.key_out_of_range.next = key_out_of_range;
        hwif_in.CH_STATUS.ch_fsm_state.next = ch_fsm_state;
        hwif_in.CH_STATUS.sync_active.next = sync_active;
        hwif_in.CH_INT_STATUS.key_oor_stat.hwset = key_oor_event;
        hwif_in.CH_INT_STATUS.fifo_ovf_stat.hwset = fifo_ovf_event;
        hwif_in.CH_DICT_STATUS.occupied_entries_scaled.next = occupied_entries_scaled;
        hwif_in.CH_DICT_STATUS.dict_full.next = dict_full;
        hwif_in.CNT_CH_DECODED.value.next = cnt_ch_decoded;
        hwif_in.CNT_CH_DESYNC.value.next = cnt_ch_desync;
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
        .s_cpuif_req,
        .s_cpuif_req_is_wr,
        .s_cpuif_addr,
        .s_cpuif_wr_data,
        .s_cpuif_wr_biten,
        .s_cpuif_req_stall_wr,
        .s_cpuif_req_stall_rd,
        .s_cpuif_rd_ack,
        .s_cpuif_rd_err,
        .s_cpuif_rd_data,
        .s_cpuif_wr_ack,
        .s_cpuif_wr_err,
        .hwif_in,
        .hwif_out
    );
endmodule
`endif
