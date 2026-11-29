# SPDX-FileCopyrightText: 2026 CoreTensor Inc.
# SPDX-License-Identifier: CERN-OHL-P-2.0
#
# Common shared packages and components (hardware source manifest)
#
# Compile order matters.  Self-locating: paths are prefixed with COMMON_DIR,
# the directory holding this file, so consumers can include it from their
# submodule (include common/sources.mk  ->  COMMON_DIR = common).
ifndef COMMON_SOURCES_MK
COMMON_SOURCES_MK := 1
COMMON_DIR := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

COMMON_PKGS := $(COMMON_DIR)/rtl/safe_numeric_pkg.vhd \
               $(COMMON_DIR)/rtl/axi4_pkg.vhd \
               $(COMMON_DIR)/rtl/axi4lite_pkg.vhd \
               $(COMMON_DIR)/rtl/axi_dma_pkg.vhd \
               $(COMMON_DIR)/rtl/rv32i_base_pkg.vhd \
               $(COMMON_DIR)/rtl/axi_burst_splitter.vhd \
               $(COMMON_DIR)/rtl/dmem_dma_engine.vhd \
               $(COMMON_DIR)/rtl/dma_arbiter.vhd \
               $(COMMON_DIR)/rtl/msix_engine.vhd \
               $(COMMON_DIR)/rtl/axil_to_regbus.vhd

# PCI/PCIe Type 0 configuration space + MSI-X capability (device-neutral).
# Device-specific ID/BAR packages live with each device (gpu, usb, nvme, ...).
PCI_PKGS := $(COMMON_DIR)/rtl/pci_pkg.vhd

PCI_RTL := $(COMMON_DIR)/rtl/pci_cfg_msix.vhd

# Simple AXI4 BRAM slave (memory model for FPGA test harnesses and benches;
# needs COMMON_PKGS).  Historical name eth_bram_axi_slave.
COMMON_AXI_BRAM := $(COMMON_DIR)/rtl/eth_bram_axi_slave.vhd
endif
