# Карты регистров TDL

Карта регистров передатчика описана в SystemRDL. Из этого исходника PeakRDL генерирует регистровый блок SystemVerilog, UVM RAL-модель и HTML-документацию. Все три результата хранятся в репозитории и готовы к использованию в RTL и тестах. [Исходник карты регистров](tx_regs.rdl)

## Требования

Для генерации нужны GNU Make, Python и PeakRDL. Пакет `peakrdl` включает используемые экспортёры `regblock`, `uvm` и `html`.

```sh
python -m pip install peakrdl
peakrdl --plugins
```

Команда `peakrdl` должна быть доступна в `PATH`. В Windows можно использовать `mingw32-make` в командах ниже.

## Генерация

После изменения `tx_regs.rdl` обновите все три результата из корня репозитория.

```sh
make -C rdl all
```

В каталоге `rdl/` для этого достаточно команды `make all`. Любую из целей ниже можно запустить отдельно, например `make -C rdl rtl`.

| Цель | Результат |
| --- | --- |
| `rtl` | RTL регистрового блока и пакет типов. [`tx_regs.sv`](../rtl/gen/tx_regs.sv) · [`tx_regs_pkg.sv`](../rtl/gen/tx_regs_pkg.sv) |
| `uvm` | RAL-модель для UVM-стендов. [`tx_reg_model.sv`](../dbg/common/gen/tx_reg_model.sv) |
| `html` | HTML-карта с описаниями регистров и полей. [`index.html`](../docs/html/tx_regs/index.html) |

RTL по умолчанию генерируется с интерфейсом `passthrough`, который использует SPI-обёртка передатчика. [Makefile](Makefile) · [Описание карты регистров](../docs/modules/transmitter/tx_regs.md) · [Верификация](../dbg/README.md)

## Приёмник

`rx_global_regs.rdl` задаёт глобальный банк и общую карту адресов для HTML. `rx_channel_regs.rdl` задаёт канальный банк с относительными адресами. В RDL параметр `CH_INDEX` задаёт значения сброса для HTML и RAL. В RTL тот же индекс передаётся параметром обёртки. [Карта RX в спецификации](../docs/spec.md#7-регистры-и-карта-памяти-приемника-tdl_rx_top)

```sh
make -C rdl rx NUM_CHANNELS=4
```

`NUM_CHANNELS` принимает значения от 1 до 4, по умолчанию 4. Цель `rx-rtl` генерирует канальный модуль `rx_channel_regs_core`, глобальный модуль `rx_global_regs` и их пакеты типов в `rtl/gen/`. При смене `NUM_CHANNELS` заново сгенерируйте глобальный RTL и RAL по тем же путям. Цель `rx-html` формирует общую карту в `docs/html/rx_regs/n<N>/`. [HTML-карта для четырёх каналов](../docs/html/rx_regs/n4/index.html)

### Подключение канального банка в RTL

Для каждого канала в `tdl_rx_top` создаётся экземпляр `tdl_rx_channel_regs` в цикле `for (genvar i = 0; i < NUM_CHANNELS; i++)` с параметром `.CH_INDEX(8'(i))`. Обёртка инстанцирует общий `rx_channel_regs_core`. Внешние регистры `CH_TID_CFG` и `CH_MSI_VECTOR` хранятся в обёртке и при `rst_n` получают `CH_INDEX`. Их адреса, доступ и поля заданы в RDL. [Обёртка канала](../rtl/receiver/tdl_rx_channel_regs.sv)

Глобальный банк принимает 8-битный адрес, а обёртка канала — 6-битный адрес относительно базы `0x0100 + 0x40 × i`. Декодер проверяет полный системный адрес перед выделением локального смещения. После запроса он использует сигналы готовности и подтверждения `passthrough` выбранного банка. `NUM_CHANNELS` верхнего модуля берётся из конфигурации глобального банка `rx_global_regs_pkg::NUM_CHANNELS`.

Для компиляции перед обёрткой подключите `rtl/gen/rx_channel_regs_core_pkg.sv` и `rtl/gen/rx_channel_regs_core.sv`.

В базовой карте `RX_ACTIVE_CH_MASK` содержит `N` битов с начальным значением `(1 << N) - 1`. `RX_ARBITER_CTRL` читается как `0x4`, `CH_TIMEOUT` как `0x3E8`, а поля активного CRC и счётчик его ошибок как нули. Адреса этих регистров зарезервированы за ними для следующих этапов.

### UVM RAL для одного канала

Цель `rx-uvm` генерирует глобальную модель `dbg/common/gen/rx_global_reg_model.sv` и общую для всех каналов модель `dbg/common/gen/rx_channel_reg_model.sv`. Для канального sequence передайте экземпляр модели нужного канала. В настройке окружения установите базовый адрес и ожидаемые значения сброса для этого экземпляра.

```systemverilog
rx_channel_reg_model::rx_channel_regs channel_regs;

channel_regs = new($sformatf("channel_%0d_regs", channel));
channel_regs.build();
channel_regs.default_map.set_base_addr('h0100 + 'h40 * channel);
channel_regs.CH_TID_CFG.tid_val.set_reset(channel);
channel_regs.CH_MSI_VECTOR.msi_data_payload.set_reset(channel);
channel_regs.lock_model();
channel_regs.reset();
```

Для доступа через `iolink` подключите к `default_map` sequencer и adapter окружения.
