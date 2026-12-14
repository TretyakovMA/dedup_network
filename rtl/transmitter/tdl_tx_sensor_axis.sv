`ifndef TDL_TX_SENSOR_AXIS
`define TDL_TX_SENSOR_AXIS

module tdl_tx_sensor_axis (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        block_new,

    input  logic        sample_valid,
    output logic        sample_ready,
    input  logic [1:0]  sample_slot,
    input  logic [15:0] sample_raw,

    output logic [31:0] m_axis_tdata,
    output logic        m_axis_tvalid,
    input  logic        m_axis_tready,
    output logic        m_axis_tlast
);

    // Планировщик использует sample_ready как признак свободного регистра.
    assign sample_ready = rst_n && !m_axis_tvalid;
    assign m_axis_tlast = 1'b0;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axis_tdata  <= '0;
            m_axis_tvalid <= 1'b0;
        end 
        else if (block_new) begin
            // На фронте команды TX уже закрыл запись в FIFO. Отменяем ожидающее слово.
            m_axis_tvalid <= 1'b0;
        end 
        else if (sample_valid && sample_ready) begin
            m_axis_tdata  <= {19'b0, sample_slot, sample_raw[15:5]};
            m_axis_tvalid <= 1'b1;
        end 
        else if (m_axis_tvalid && m_axis_tready) begin
            m_axis_tvalid <= 1'b0;
        end
    end

endmodule
`endif
