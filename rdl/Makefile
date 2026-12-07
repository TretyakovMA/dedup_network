# Переменные конфигурации
RDL_NAME     = tx_regs
RDL_SRC      = $(RDL_NAME).rdl
OUT_DIR      = gen
OUT_FILE     = tx_reg_model

RTL_DIR      = ../rtl/$(OUT_DIR)
UVM_DIR      = ../dbg/common/$(OUT_DIR)
HTML_DIR     = ../docs/html/$(RDL_NAME)


PEAKRDL      = peakrdl
CPU_IF       = passthrough   # Варианты: passthrough,apb3,apb3-flat,apb4,apb4-flat,axi4-lite,axi4-lite-flat,avalon-mm,avalon-mm-flat,wishbone,wishbone-flat,obi,obi-flat

NUM_CHANNELS          ?= 4
RX_SRC                 = rx_channel_regs.rdl rx_global_regs.rdl
RX_HTML_DIR            = ../docs/html/rx_regs
RX_REGBLOCK            = $(PEAKRDL) regblock --cpuif $(CPU_IF) --err-if-bad-addr --default-reset arst_n

.PHONY: all rtl uvm html help rx rx-rtl rx-uvm rx-html rx-check-channels rx-global-rtl rx-channel-rtl

all: rtl uvm html

# 1. Генерация RTL (SystemVerilog)
rtl: $(RDL_SRC)
	$(PEAKRDL) regblock $(RDL_SRC) -o $(RTL_DIR) --cpuif $(CPU_IF) --err-if-bad-addr

# 2. Генерация UVM RAL модели
uvm: $(RDL_SRC)
	$(PEAKRDL) uvm $(RDL_SRC) -o $(UVM_DIR)/$(OUT_FILE).sv

# 3. Генерация HTML документации
html: $(RDL_SRC)
	$(PEAKRDL) html $(RDL_SRC) -o $(HTML_DIR)




rx: rx-rtl rx-uvm rx-html

rx-check-channels:
ifeq ($(filter 1 2 3 4,$(NUM_CHANNELS)),)
	$(error NUM_CHANNELS must be 1, 2, 3 or 4)
endif

rx-rtl: rx-global-rtl rx-channel-rtl

rx-global-rtl: $(RX_SRC) | rx-check-channels
	$(RX_REGBLOCK) $(RX_SRC) -t rx_global_regs -P NUM_CHANNELS=$(NUM_CHANNELS) --addr-width 8 -o $(RTL_DIR)

rx-channel-rtl: rx_channel_regs.rdl | rx-check-channels
	$(RX_REGBLOCK) rx_channel_regs.rdl --addr-width 6 --module-name rx_channel_regs_core --package-name rx_channel_regs_core_pkg -o $(RTL_DIR)

rx-uvm: $(RX_SRC) | rx-check-channels
	$(PEAKRDL) uvm $(RX_SRC) -t rx_global_regs -P NUM_CHANNELS=$(NUM_CHANNELS) -o $(UVM_DIR)/rx_global_reg_model.sv
	$(PEAKRDL) uvm rx_channel_regs.rdl -t rx_channel_regs -o $(UVM_DIR)/rx_channel_reg_model.sv

rx-html: $(RX_SRC) | rx-check-channels
	$(PEAKRDL) html $(RX_SRC) -t rx_regs -P NUM_CHANNELS=$(NUM_CHANNELS) -o $(RX_HTML_DIR)

help:
	@echo Available targets:
	@echo   make all     - Generate RTL, UVM, and HTML (default)
	@echo   make rtl     - Generate SystemVerilog RTL code
	@echo   make uvm     - Generate UVM register model
	@echo   make html    - Generate HTML documentation
	@echo   make rx NUM_CHANNELS=4 - Generate RX RTL, bank-level UVM RAL, and HTML
