<!--
SPDX-FileCopyrightText: 2026 CoreTensor Inc.
SPDX-License-Identifier: CERN-OHL-P-2.0
-->

# Shared RTL for CoreTensor devices

Common supplies the VHDL-2008 contracts that CoreTensor controllers use
to connect to the open-source PC fabric. Device RTL reuses the same bus
records, DMA arbitration, PCI function registers and interrupt message
logic. Each consumer pins Common as a Git submodule.

```mermaid
flowchart LR
    CLIENT["Device DMA clients"] --> ARB["DMA arbiter"] --> RAM["System AXI4"]
    CFG["Host PCI config"] --> PCI["PCI function registers"]
    PCI --> MSI["MSI-X engine"] --> IRQ["Interrupt fabric"]
```

| Integration task | Shared RTL |
| --- | --- |
| Move data | 64-bit-address, 128-bit-data AXI4 records, DMA channel records and a shared single-transaction arbiter. A write splitter and local-memory export engine serve firmware responses. |
| Expose registers | AXI4-Lite records, a flat register-bus adapter and parameterized PCI Type 0 configuration space. |
| Deliver interrupts | MSI-X vector table, masks and pending bits with a separate AXI4-Lite message master. |
| Reuse test and firmware support | BRAM-backed AXI memory for harnesses, RV32I instruction helpers and metavalue-safe numeric conversions. |

## Build and verify

```sh
git clone https://github.com/CoreTensor/common.git
cd common
make setup
make check
make unit-test MODULE=pci_cfg
```

The local GHDL gate tests PCI configuration space and compiles the shared
RTL. Downstream controllers cover DMA, interrupt delivery and FPGA
harness use in context.

See [DESIGN.md](DESIGN.md), [ROADMAP.md](ROADMAP.md) and [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Copyright 2026 CoreTensor Inc.

This source describes Open Hardware and is licensed under the CERN-OHL-P v2
(CERN Open Hardware Licence Version 2 - Permissive). You may redistribute
and modify this documentation and make products using it under the terms of
the CERN-OHL-P v2 (https://cern.ch/cern-ohl). This documentation is
distributed WITHOUT ANY EXPRESS OR IMPLIED WARRANTY, INCLUDING OF
MERCHANTABILITY, SATISFACTORY QUALITY AND FITNESS FOR A PARTICULAR PURPOSE.
Please see the CERN-OHL-P v2 for applicable conditions.

Source location: https://github.com/CoreTensor/common

See [LICENSE](LICENSE).
