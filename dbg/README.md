# Верификация TDL в QuestaSim

Модульные стенды проверяют общие FIFO и отдельные блоки передатчика. Интеграционный UVM-стенд `tdl_tx_top` проверяет регистры после сброса, доступ к их полям по SPI и прохождение трафика. В тестах трафика scoreboard сравнивает принятые SDR-кадры с результатом эталонной модели. [Стенды FIFO](tb/common/) · [Стенды блоков передатчика](tb/transmitter/block/) · [UVM-стенд передатчика](tb/transmitter/tdl_tx_top/)

## Требования

- GNU Make. В Windows можно использовать `mingw32-make` в командах ниже.
- QuestaSim с командами `vlib`, `vmap`, `vlog` и `vsim` в `PATH`.
- Для UVM-стендов нужна UVM 1.2. Задайте переменную окружения `QUESTA_HOME` с путём к корню установки QuestaSim или передайте `QUESTASIM_DIR` в Make. При отдельной установке UVM укажите `UVM_SRC` для каталога исходников и `UVM_DPI` для пути к библиотеке DPI без расширения.

## Модульные тесты

Команды с `make -C` выполняются из корня репозитория. Например, тест контроллера передатчика запускается так.

```sh
make -C dbg/tb/transmitter/block/tdl_tx_controller/run unit SEED=1
```

Для другого блока укажите его каталог `run/`. Внутри этого каталога достаточно команды `make unit`. Для модульного стенда `make run` запускает тот же тест.

## UVM-тесты передатчика

```sh
make -C dbg/tb/transmitter/tdl_tx_top/run help
make -C dbg/tb/transmitter/tdl_tx_top/run tx_reg_hw_reset_test SEED=1
make -C dbg/tb/transmitter/tdl_tx_top/run tx_bypass_test SEED=1
make -C dbg/tb/transmitter/tdl_tx_top/run tx_tinylfu_bf_test SEED=1
```

`help` показывает цели стенда. Список включает проверку регистров, Bypass, все четыре политики словаря и варианты трафика с разными настройками SDR. `make run` в этом стенде запускает `tx_base_test`. [Список целей и параметры сценариев](tb/transmitter/tdl_tx_top/run/testlist.inc)

Для собственного сценария передайте параметры в `PLUSARGS` цели `tx_traffic_test`. Например, эта команда запускает SLRU с плотным трафиком.

```sh
make -C dbg/tb/transmitter/tdl_tx_top/run tx_traffic_test SEED=1 PLUSARGS="+ALGO=SLRU +DENSE_TRAFFIC"
```

## Параметры запуска и результаты

| Параметр | Назначение |
| --- | --- |
| `SEED=1` | Задаёт seed для повторяемого запуска. По умолчанию выбирается случайный seed. |
| `GUI=ON` | Запускает QuestaSim с графическим интерфейсом. |
| `SAVE_WLF=OFF` | Отключает запись waveform WLF. |
| `SAVE_VCD=ON` | Сохраняет waveform в VCD. |
| `COVERAGE=ON` | Включает сбор покрытия и сохраняет результат в UCDB. |
| `RUN_DIR=<каталог>` | Переопределяет каталог результатов запуска. |

Лог компиляции `compile.log` пишется в каталог `run/` стенда. По умолчанию там же сохраняются лог симуляции и WLF. Именованные варианты трафика передатчика сохраняют их в `run/runs/<цель>/`. [Общие цели и параметры Make](common/scripts/questa.mk)
