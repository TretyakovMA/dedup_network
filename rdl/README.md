# Карта регистров передатчика TDL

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
