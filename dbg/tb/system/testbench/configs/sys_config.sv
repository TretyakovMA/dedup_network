`ifndef SYS_CONFIG
`define SYS_CONFIG

typedef enum {
    CONSTANT, RANDOM_WALK, UNIFORM, ZIPF, HOT_COLD,
    SCAN, PHASE_CHANGE, CYCLIC, SPIKE, MULTISENSOR, SCAN_RESISTANCE,
    DELAYED_REUSE, DELAYED_REUSE_RANDOM
} sys_traffic_mode_t;

class sys_config extends uvm_object;
    `uvm_object_utils(sys_config)

    clock_uvc_config    clk_cfg;
    reset_uvc_config    rst_cfg;
    axis_config         axis_agent_cfg;
    iolink_config       iolink_agent_cfg;
    i2c_config          i2c_agent_cfg;
    spi_config          spi_agent_cfg;

    // У всех TX общие параметры и одинаковый набор датчиков на отдельных шинах.
    policy_algo_t algo_sel[`NUM_CHANNELS];
    bit           bypass_en;
    bit           refresh_en;
    bit [1:0]     refresh_period;
    bit           bf_en = 1;
    bit           cu_disable;
    bit           aging_disable;
    bit [15:0]    aging_period = 1024;
    bit [7:0]     slru_thresh = 64;
    bit [15:0]    sdr_clk_div = 8;
    bit [5:0]     int_enable = 6'h38;
    bit           i2c_fast_debug;
    bit [7:0]     i2c_poll_period = 10; // Единица регистра — 10 мс на слот.
    bit [7:0]     tid_base = 8'h10;

    sys_traffic_mode_t mode = RANDOM_WALK;
    bit fill_dict;
    int unsigned axis_count;
    time axis_timeout = 250ms;
    int sensor_seed;
    int temp_code = 25 * 8;
    int unsigned temp_hold_probability_pct = 90;
    int unsigned workset_size = 1024;
    real zipf_alpha = 1.0;
    int unsigned hot_probability_pct = 90;
    int unsigned spike_probability_pct = 5;
    int unsigned spike_length = 1;
    int unsigned phase_length = 5000;

    function new(string name = "sys_config");
        super.new(name);

        axis_agent_cfg   = axis_config::type_id::create("axis_agent_cfg");
        iolink_agent_cfg = iolink_config::type_id::create("iolink_agent_cfg");
        spi_agent_cfg    = spi_config::type_id::create("spi_agent_cfg");
        i2c_agent_cfg    = i2c_config::type_id::create("i2c_agent_cfg");
        i2c_agent_cfg.i2c_sensor_addrs = '{7'h48, 7'h49, 7'h4a, 7'h4b};
        sensor_seed = $urandom();
        foreach (algo_sel[i])
            algo_sel[i] = policy_algo_t'(i);
    endfunction: new

    function int unsigned samples_per_round();
        return `NUM_CHANNELS * i2c_agent_cfg.i2c_sensor_addrs.size();
    endfunction

    function int unsigned fill_rounds();
        int slots = i2c_agent_cfg.i2c_sensor_addrs.size();
        // По два обхода на код для допуска TinyLFU и продвижения в Protected у SLRU.
        return 2 * ((SYS_DICT_SIZE + slots - 1) / slots);
    endfunction

    // Общие границы этапов для генератора I²C и снимков счётчиков по SPI.
    function int unsigned hot_rounds();
        return mode == SCAN_RESISTANCE ? 16 : 32;
    endfunction

    function int unsigned training_end();
        return 128 + hot_rounds() * (mode == SCAN_RESISTANCE ? 4 : 3);
    endfunction

    function bit [7:0] get_mode_reg_value(int i);
        return {3'b0, bf_en, aging_disable, cu_disable, algo_sel[i]};
    endfunction

    function bit [7:0] get_ctrl_reg_value(bit tx_en);
        return {3'b0, refresh_period, refresh_en, bypass_en, tx_en};
    endfunction

    function void validate();
        if (axis_count == 0 || axis_count > 32'h7fff_ffff || axis_timeout == 0)
            `uvm_fatal(get_name(), "Expected +AXIS_COUNT=1..2147483647 and a positive timeout")
        if (!(i2c_agent_cfg.i2c_sensor_addrs.size() inside {[1:4]}) ||
            (mode == MULTISENSOR && i2c_agent_cfg.i2c_sensor_addrs.size() != 4))
            `uvm_fatal(get_name(), "Expected 1..4 sensors, exactly 4 for MULTISENSOR")
        foreach (i2c_agent_cfg.i2c_sensor_addrs[i]) begin
            foreach (i2c_agent_cfg.i2c_sensor_addrs[j])
                if (j < i && i2c_agent_cfg.i2c_sensor_addrs[j] == i2c_agent_cfg.i2c_sensor_addrs[i])
                    `uvm_fatal(get_name(), "Each sensor on an I2C bus needs a unique address")
        end
        if (temp_hold_probability_pct > 100 || hot_probability_pct > 100 || spike_probability_pct > 100)
            `uvm_fatal(get_name(), "Probabilities must be in the range 0..100")
        if (!(workset_size inside {[1:2048]}) || zipf_alpha < 0 || phase_length == 0 || spike_length == 0)
            `uvm_fatal(get_name(), "Invalid workset size, Zipf exponent, phase or spike length")
        if (temp_code < -1024 || temp_code > 1023 || slru_thresh == 0)
            `uvm_fatal(get_name(), "Invalid LM75AD temperature code or SLRU threshold")
    endfunction
endclass
`endif
