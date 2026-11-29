<!--
SPDX-FileCopyrightText: 2026 CoreTensor Inc.
SPDX-License-Identifier: CERN-OHL-P-2.0
-->

# CLAUDE.md

## Project Overview

common: shared VHDL-2008 packages and components (AXI4/AXI4-Lite types,
DMA engine and arbiter, MSI-X engine, PCI Type 0 config space, safe numeric
helpers) used by every CoreTensor core. See README.md for the block table.

**Language constraint:** VHDL-2008 only.

## Layout

```
rtl/          synthesizable sources
tests/vunit/  tb_<module>.vhd testbenches (auto-discovered)
sources.mk    compile-order manifest (COMMON_PKGS, PCI_PKGS, PCI_RTL, COMMON_AXI_BRAM)
common.mk     project rules;  Makefile: thin entry point
rtl-build/    pinned submodule: shared make rules (GROUP_RULES etc.)
```

## Build

```bash
make check                          # lint (--warn-error) + unit tests
make unit-test MODULE=pci_cfg       # one testbench
make check RTL_BUILD=../rtl-build   # against a live rtl-build checkout
```

## Policies

- Changes here affect every core: test representative consumers against
  your working tree, e.g. `make -C ../gpu check COMMON=$PWD`.
- Keep this repository free of device- or core-specific code.
- If the test is correct, fix the RTL. Run `make check` before committing.
- New files carry the SPDX header (copyright CoreTensor Inc.,
  license CERN-OHL-P-2.0).
