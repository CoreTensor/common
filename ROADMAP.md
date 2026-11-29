<!--
SPDX-FileCopyrightText: 2026 CoreTensor Inc.
SPDX-License-Identifier: CERN-OHL-P-2.0
-->

# Roadmap

Planned consolidation of RTL that is currently duplicated across the core
repositories into this one. Each item lands here first; the cores then bump
their `common` pin and drop their copy.

## Shared RV32I policy processor

Four cores carry their own RV32I-subset microcontroller with
core-specific extensions, firmware ROM and data-memory packages:

| Core | Entity | File |
|---|---|---|
| ahci | `app_core` | `rtl/app_core.vhd` |
| nvme | `npp_core` | `rtl/npp_core.vhd` |
| usb | `usb_app_core` | `rtl/usb_app_core.vhd` |
| eth | `epp_core` | `rtl/epp_core.vhd` |

Goal: one parameterized RV32I core in common (base pipeline, register file,
DMEM/IMEM interfaces, DMA hooks), with each device keeping only its ISA
extensions, firmware and memory map. Start by diffing the four to find the
common subset; keep each core's testbenches passing at every step.

## Asynchronous FIFO

`eth_async_fifo` (eth) and `sata_async_fifo` (ahci) are separate
clock-domain-crossing FIFOs. Replace both with one generic, verified
`async_fifo` here.
