<!--
SPDX-FileCopyrightText: 2026 CoreTensor Inc.
SPDX-License-Identifier: CERN-OHL-P-2.0
-->

# Shared RTL integration design

The library exposes reusable bus contracts and small pieces of device
infrastructure. A storage, network, USB or graphics controller supplies
its own command semantics, DMA clients, register map and interrupt
policy. The integration connects those clients to the shared blocks and
routes their transactions on the system fabric.

```mermaid
flowchart TB
    HOST["Host configuration and BAR access"] --> PCI["PCI Type 0 configuration"]
    HOST --> REG["AXI4-Lite register adapter"]
    REG --> DEV["Device register bank"]
    REG --> MSG["MSI-X table and pending bits"]
    PCI -->|Enable and mask| MSG
    DEV -->|Interrupt requests| MSG
    MSG --> INTF["AXI4-Lite interrupt fabric"]
    DMA["Device DMA clients"] --> ARB["DMA arbiter"]
    MEM["Firmware data memory"] --> EXPORT["DMEM export and optional splitter"]
    EXPORT --> ARB
    ARB --> SYS["AXI4 host memory"]
```

## AXI and DMA ownership

[axi4_pkg](rtl/axi4_pkg.vhd) defines 64-bit addresses, 128-bit data
and four-bit IDs. [axi_dma_pkg](rtl/axi_dma_pkg.vhd) defines the
device-to-arbiter request and response records. A request carries a byte
address and a beat count from 1 through 256, which the arbiter converts
to AXI's zero-based AxLEN. Each write beat carries 16 byte strobes.

[dma_arbiter](rtl/dma_arbiter.vhd) picks one read or write request at
a time. Fixed priority scans reads before writes, in channel order.
Round robin starts after the last grant. Once selected, the channel
retains the data path through the end of the read burst or the write
response. Consumers can apply read-data and write-response backpressure
using the per-channel inputs. The initiator owns request and data until
accepted. Consumers that require DMA completion before notification use
the write response, as distinct from data-beat acceptance.

The arbiter uses the address and length supplied by its clients. Transfer
geometry and 4 KiB boundary compliance belong to those clients.
[axi_burst_splitter](rtl/axi_burst_splitter.vhd) divides a logical write
into at most 256 beats per burst and clips bursts at a 4 KiB boundary.

## Firmware data export

[dmem_dma_engine](rtl/dmem_dma_engine.vhd) reads synchronous local data
memory with a priming cycle and streams it to a DMA write channel. It
has two interface forms. Read the trigger size in conjunction with the
generics: it can mean a last beat index or a dword count.

| Form | Consumer examples | Transfer behavior |
| --- | --- | --- |
| Direct | AHCI received FIS and USB firmware data | Single burst with final byte strobes for a partial beat. |
| Split | NVMe Identify and log data | Full-size beats and internal boundary splitting. |

The wrapper selects the memory base/host address, interprets the
trigger length and maps completion to its firmware protocol.
[rv32i_base_pkg](rtl/rv32i_base_pkg.vhd) supplies shared encoders and
immediate decoders used by the embedded policy processors.

## PCI and register integration

[pci_cfg_msix](rtl/pci_cfg_msix.vhd) handles PCI Type 0 identity,
configuration read/write data, BAR sizing, and optional MSI-X and power
management capabilities. The consumer supplies class and device IDs,
BAR masks and capability layout. The system uses the returned BAR
base and enable to steer MMIO. The consumer decides how its data and IRQ
paths use Memory Space Enable, Bus Master Enable and INTx Disable.

[axil_to_regbus](rtl/axil_to_regbus.vhd) accepts AXI4-Lite MMIO and
converts it to read and write strobes for a flat register file. Device
integration owns address selection, external register semantics and any
clock-domain crossings.

## Interrupt messages

[msix_engine](rtl/msix_engine.vhd) holds the per-vector message address,
data and mask and captures interrupt requests in pending bits. It
chooses the lowest-numbered eligible pending vector. Function and vector
masking block delivery while requests can remain pending. The engine
writes a message over AXI4-Lite and acknowledges the vector after the
write response.

The device integration decodes the advertised table and PBA addresses
and keeps them separate from device registers. The RTL table address
input exposes four entry-index bits, so it reaches 16 table slots.
Message output uses the lower 32 address bits. Integrations advertising
more slots or higher message addresses need to account for these bounds.

## Reuse and verification

Use [sources.mk](sources.mk) to compile the shared bus and DMA packages
and RTL (`COMMON_PKGS`), PCI groups (`PCI_PKGS`, `PCI_RTL`), or test
memory (`COMMON_AXI_BRAM`) in dependency order. The
[BRAM AXI slave](rtl/eth_bram_axi_slave.vhd) models host memory for
downstream benches and FPGA harnesses. Its direct access port is useful
for loading commands or reading test output.

`make check` runs warning-as-error analysis and the
[PCI configuration bench](tests/vunit/tb_pci_cfg.vhd). Test behavior
that involves multiple controllers or fabric integration in the consuming
repository. The [dependency workflow](rtl-build/docs/workflow.md) covers
using a shared checkout during development and publishing a pinned
revision.
