# Remote I/O adapter firmware (ESP32)

Fixed firmware that turns an ESP32 DevKit V1 into a remote I/O adapter for the PLC simulator over
USB serial (115200 8N1). Protocol v1 and design: [`docs/remote-io-spec.md`](../../docs/remote-io-spec.md).
Shared test vectors: [`docs/remote-io-vectors.json`](../../docs/remote-io-vectors.json).

## Build, flash, test

```
pio run -e esp32dev                # build
pio run -e esp32dev -t upload      # flash (board on USB)
pio test -e native                 # host unit tests (Unity, ASan/UBSan, -Werror)
make check                         # vectors up to date, clang-format, cppcheck, host tests
make firmware                      # same as pio run -e esp32dev
python3 tools/gen_vectors.py       # regenerate the shared vectors (never edit them by hand)
```

`make check` reports `SKIPPED` for clang-format or cppcheck if they are not installed.
Do not open a serial monitor while the simulator is connected: the port carries binary frames.

## Wiring: edit `include/io_mapping.h` (the only file to edit)

One line per point, `-1` = unused. A wrong choice stops the build with a message.

| Points | Default GPIO | Wiring |
|---|---|---|
| DI 0..7 | 4, 5, 13, 14, 16, 17, 18, 19 | button to GND, internal pull-up, active-low |
| DO 0..7 | 21, 22, 23, 27, 32, 33, 2, 15 | LED + 330 ohm to GND, active-high |
| AI 0..1 | 34, 35 | potentiometer wiper, ends on 3V3 and GND (ADC1, 0-3.3 V) |
| AO 0..1 | 25, 26 | DAC1, DAC2 (0-3.3 V, weak: buffer for loads) |

Rules checked at compile time: AO only 25/26; AI only ADC1 (32..39); GPIO 34..39 never DO; no GPIO
used twice; GPIO 1/3 (UART0 protocol), 6..11 (flash) and non-existent pins rejected.
Relay modules are usually active-low: set the active-low flag to 1 for those DO points.
GPIO 2 and 15 (default DO6/DO7) are boot strapping pins: keep their loads light and disconnect
them if the board does not boot.

## Behaviour

- UART0 (USB bridge) only. Logging is **off** after the boot banner (the reset reason is logged
  once before the protocol starts), because any log line on UART0 would corrupt frames. The ROM
  boot banner cannot be disabled; the parser resyncs on `0xA5`.
- Comm watchdog: no valid request for 500 ms sets all DO inactive and AO to 0; status bit0 is
  reported on the next reply. Bit1 reports a CRC error since the last reply.
- Task watchdog (2 s) is fed by the I/O task every loop (at most about 10 ms).

## Layout

| Path | What |
|---|---|
| `lib/remote_io_proto/` | portable C11 codec, parser, link watchdog logic, scaling (no ESP-IDF) |
| `src/` | `main.c` (app_main + I/O task), `board_io.c` (GPIO, ADC1 oneshot, DAC oneshot) |
| `include/io_mapping.h` | pin mapping and compile-time checks |
| `test/test_remote_io_proto/` | Unity host tests; `vectors.h` is generated |
| `tools/gen_vectors.py` | generates the shared JSON and `vectors.h` |

## Not applicable (simple teaching adapter)

OTA and custom partitions (default partition table), NVS settings, security/network hardening
(USB serial only, no Wi-Fi), and power management (USB powered).
