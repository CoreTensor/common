<!--
SPDX-FileCopyrightText: 2026 CoreTensor Inc.
SPDX-License-Identifier: CERN-OHL-P-2.0
-->

# common

Shared VHDL-2008 packages and components used across the CoreTensor RTL
portfolio: AXI4 / AXI4-Lite bus types, DMA plumbing, MSI-X interrupts, a
generic PCI Type 0 configuration space, and metavalue-safe numeric helpers.

`common` is a dependency (Git submodule at `./common`) of every core
repository. It is licensed permissively (CERN-OHL-P-2.0) so that both
commodity and premium cores, and third-party designs, can build on it.

## Blocks

| File | Entity / package | Purpose |
|---|---|---|
| `rtl/safe_numeric_pkg.vhd` | `safe_numeric_pkg` | Metavalue-safe conversions (`safe_to_nat` returns 0 for 'U'/'X'/'Z'/'W'/'-' inputs) that keep simulation free of NUMERIC_STD warnings; synthesizable |
| `rtl/axi4_pkg.vhd` | `axi4_pkg` | Unified AXI4-Full record types: 64-bit address, 128-bit data, 4-bit ID |
| `rtl/axi4lite_pkg.vhd` | `axi4lite_pkg` | AXI4-Lite record types for MMIO register interfaces |
| `rtl/axi_dma_pkg.vhd` | `axi_dma_pkg` | DMA channel record types shared by N-channel arbiters (NVMe, AHCI, USB, GPU) |
| `rtl/rv32i_base_pkg.vhd` | `rv32i_base_pkg` | RV32I base-ISA constants, immediate extraction and encoders shared by the embedded policy processors in AHCI, NVMe, USB and Ethernet |
| `rtl/axi_burst_splitter.vhd` | `axi_burst_splitter` | Splits a logical write transfer into AXI-legal bursts that never cross a 4 KB boundary |
| `rtl/dmem_dma_engine.vhd` | `dmem_dma_engine` | DMEM-to-host DMA engine: given host address + size, reads a local data memory and writes it to the host over AXI4 |
| `rtl/dma_arbiter.vhd` | `dma_arbiter` | N-channel DMA arbiter onto one AXI4 master; round-robin or fixed priority |
| `rtl/msix_engine.vhd` | `msix_engine` | MSI-X interrupt engine: table + PBA in registers, parameterized by number of vectors |
| `rtl/axil_to_regbus.vhd` | `axil_to_regbus` | AXI4-Lite slave to flat register bus (single-cycle read/write enables) |
| `rtl/pci_pkg.vhd` | `pci_pkg` | PCI Type 0 configuration-space constants and offsets |
| `rtl/pci_cfg_msix.vhd` | `pci_cfg_msix` | Generic PCI Type 0 configuration space with BAR sizing, optional MSI-X and power-management capabilities; each device supplies its IDs/BARs from its own `pci_<dev>_pkg` |
| `rtl/eth_bram_axi_slave.vhd` | `eth_bram_axi_slave` | BRAM-backed AXI4 slave with burst support (128-bit data); used as host-memory model in FPGA test harnesses and benches (historical name) |

Device-specific PCI ID/BAR packages live with each device (`gpu`, `usb`,
`nvme`, `ahci`, `eth`, `soc`).

### Make manifest

`sources.mk` defines, in compile order and prefixed with `$(COMMON_DIR)`:

| Variable | Contents |
|---|---|
| `COMMON_PKGS` | packages and DMA/MSI-X/regbus components |
| `PCI_PKGS`, `PCI_RTL` | `pci_pkg`, `pci_cfg_msix` |
| `COMMON_AXI_BRAM` | `eth_bram_axi_slave` |

## Consumers

| Repository | Uses |
|---|---|
| pc, flash, quartz, spirit, jg86 | `safe_numeric_pkg`, AXI packages |
| eth, ahci, usb, nvme, gpu | AXI, DMA, MSI-X, PCI config space, `rv32i_base_pkg` |
| soc | all of the above plus `axil_to_regbus` |

## Quick start

```sh
git clone https://github.com/CoreTensor/common.git
cd common
make setup        # check out the pinned rtl-build submodule
make check        # lint (--warn-error) + unit tests
```

`make help` lists all targets. Use a live rtl-build checkout with
`make check RTL_BUILD=../rtl-build`. See `rtl-build/docs/workflow.md`.

## Tests

| Testbench | Covers |
|---|---|
| `tests/vunit/tb_pci_cfg.vhd` | `pci_cfg_msix`: IDs, command register, BAR sizing |

The other blocks are exercised by the consuming cores' test suites.

## Validation status

Simulation (GHDL) only in this repository. The blocks are also synthesized
for FPGA as part of the consuming cores' ECP5 builds. None of this is
silicon-validated.

## Roadmap

Planned work: [ROADMAP.md](ROADMAP.md).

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
