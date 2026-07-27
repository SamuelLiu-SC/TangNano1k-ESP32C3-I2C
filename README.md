# Tang Nano 1K + ESP32-C3 I2C 16x16 Multiplier Demo

![Logo](images/79a826b3-08cc-4a42-a179-9f3c9f3d8e52.jpeg)

This project connects an ESP32-C3 I2C master to a Tang Nano 1K FPGA I2C slave.
The FPGA exposes a simple register map for a 16-bit x 16-bit multiplier.

## What It Does

- ESP32 writes operand A and operand B through I2C.
- FPGA computes product = A * B (32-bit unsigned).
- ESP32 reads the 32-bit product from FPGA registers.
- Firmware validates writes, performs stable reads, and compares FPGA result with software multiply.
- Firmware also prints a benchmark: FPGA path latency over I2C vs ESP32 local multiply speed.

## I2C Register Map

Slave address: 0x42 (7-bit)

Write side

- 0x10: A[15:8]
- 0x11: A[7:0]
- 0x12: B[15:8]
- 0x13: B[7:0]

Read side

- 0x20: P[31:24]
- 0x21: P[23:16]
- 0x22: P[15:8]
- 0x23: P[7:0]

Protocol notes

- To write operands in one transaction, send: [0x10, A_hi, A_lo, B_hi, B_lo].
- To read product, write pointer 0x20 then read 4 bytes.
- Firmware runs at 50 kHz I2C for extra timing margin.

## Project Layout

- fpga: Gowin FPGA project and VHDL sources
- esp: ESP-IDF firmware for ESP32-C3
- images: board image(s)

Key files

- fpga/src/i2c_slave_byte.vhd
- fpga/src/led.vhd
- esp/main/main.c

## Build And Program FPGA

From the fpga folder:

```bash
make build
```

Program SRAM (volatile, fast test):

```bash
make openfpgaloader
```

Program flash (persistent):

```bash
make openfpgaloader-flash
```

## Build, Flash, Monitor ESP32-C3

From the esp folder:

```bash
make build
make flash
make monitor
```

## Benchmark Output

At startup, firmware prints benchmark lines similar to:

```text
I (...) i2c_mul_16x16: Benchmark start: 200 FPGA ops, 5000000 ESP32 ops
I (...) i2c_mul_16x16: FPGA path: ok=200/200 avg=... us min=... us max=... us
I (...) i2c_mul_16x16: ESP32 local: total=... us for 5000000 mul, avg=... ns/mul
```

Interpretation

- FPGA path time is end-to-end system latency (I2C write + verify + read).
- ESP32 local time is pure CPU multiply loop cost.
- These numbers answer throughput/latency tradeoffs for this control path.

## Troubleshooting

- First sample mismatch: firmware performs startup warm-up to avoid initial-state artifacts.
- Occasional read instability: firmware uses stable product reads (multiple reads, consensus).
- Persistent mismatches:
	- confirm FPGA bitstream and ESP firmware are both updated,
	- verify board wiring and pull-ups,
	- keep I2C speed at 50 kHz.

