-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- axil_to_regbus.vhd
-- Standard: VHDL-2008
-- AXI4-Lite slave → flat register bus adapter
-- Converts AXI4-Lite transactions to single-cycle ren/wen pulses.
-- Always ready (single-beat, no backpressure).

library ieee;
use ieee.std_logic_1164.all;

use work.axi4lite_pkg.all;

entity axil_to_regbus is
    generic (
        G_ADDR_WIDTH : positive := 16
    );
    port (
        clk   : in  std_logic;
        rst   : in  std_logic;

        -- AXI4-Lite slave
        s_axil_in  : in  axi4lite_master_out_t;
        s_axil_out : out axi4lite_slave_out_t;

        -- Flat register bus
        reg_addr  : out std_logic_vector(G_ADDR_WIDTH - 1 downto 0);
        reg_wdata : out std_logic_vector(31 downto 0);
        reg_be    : out std_logic_vector(3 downto 0);
        reg_wen   : out std_logic;
        reg_ren   : out std_logic;
        reg_rdata : in  std_logic_vector(31 downto 0)
    );
end entity axil_to_regbus;

architecture rtl of axil_to_regbus is

    type state_t is (ST_IDLE, ST_RD_RESP);
    signal state : state_t := ST_IDLE;

    signal rdata_r : std_logic_vector(31 downto 0) := (others => '0');

begin

    -- Always ready for new transactions (single-cycle acceptance)
    s_axil_out.awready <= '1' when state = ST_IDLE else '0';
    s_axil_out.wready  <= '1' when state = ST_IDLE else '0';
    s_axil_out.arready <= '1' when state = ST_IDLE else '0';

    -- Write path: AW+W → single-cycle wen pulse (combinational)
    reg_wen   <= '1' when state = ST_IDLE and
                          s_axil_in.awvalid = '1' and s_axil_in.wvalid = '1'
                     else '0';
    reg_wdata <= s_axil_in.wdata;
    reg_be    <= s_axil_in.wstrb;

    -- Read path: AR → single-cycle ren pulse (combinational)
    reg_ren <= '1' when state = ST_IDLE and s_axil_in.arvalid = '1'
                   else '0';

    -- Address mux: write address has priority
    reg_addr <= s_axil_in.awaddr(G_ADDR_WIDTH - 1 downto 0)
                when s_axil_in.awvalid = '1'
                else s_axil_in.araddr(G_ADDR_WIDTH - 1 downto 0);

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state               <= ST_IDLE;
                s_axil_out.bvalid   <= '0';
                s_axil_out.bresp    <= "00";
                s_axil_out.rvalid   <= '0';
                s_axil_out.rdata    <= (others => '0');
                s_axil_out.rresp    <= "00";
                rdata_r             <= (others => '0');
            else
                -- Default: clear one-shot handshakes
                s_axil_out.bvalid <= '0';
                s_axil_out.rvalid <= '0';

                case state is
                    when ST_IDLE =>
                        -- Write: AW+W both valid → immediate B response
                        if s_axil_in.awvalid = '1' and s_axil_in.wvalid = '1' then
                            s_axil_out.bvalid <= '1';
                            s_axil_out.bresp  <= "00";
                        end if;

                        -- Read: AR valid → capture address, wait one cycle for rdata
                        if s_axil_in.arvalid = '1' then
                            state <= ST_RD_RESP;
                        end if;

                    when ST_RD_RESP =>
                        -- Register bus rdata is valid this cycle
                        s_axil_out.rdata  <= reg_rdata;
                        s_axil_out.rresp  <= "00";
                        s_axil_out.rvalid <= '1';
                        state <= ST_IDLE;
                end case;
            end if;
        end if;
    end process;

end architecture rtl;
