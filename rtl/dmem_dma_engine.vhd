-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- dmem_dma_engine.vhd
-- Standard: VHDL-2008
-- Unified DMEM-to-host DMA engine.
-- Given a trigger (host addr + size), reads from external DMEM
-- and streams as AXI writes to host memory.
--
-- Two modes selected by G_USE_BURST_SPLITTER:
--   false (AHCI): max ~7 beats, req/grant interface, WSTRB support
--   true  (NVMe): up to 64K beats, internal burst splitter, full strobes
--
-- G_IDX_IS_DWORDS:
--   false (NVMe): trigger_max_idx = last beat index (beats = max_idx + 1)
--   true  (AHCI): trigger_max_idx = dword count; beats = ceil(dwords / 4)
--
-- DMEM read is synchronous (1-cycle latency). The engine inserts a prime
-- cycle (ST_PRIME) after setting the read address before consuming data.
--
-- Pattern replaces: ahci_dmem_dma.vhd, nvme_ident_dma.vhd

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity dmem_dma_engine is
    generic (
        G_ADDR_WIDTH         : positive := 64;
        G_DATA_WIDTH         : positive := 128;
        G_MEM_ADDR_WIDTH     : positive := 12;
        G_MAX_IDX_WIDTH      : positive := 8;
        G_USE_BURST_SPLITTER : boolean  := false;
        G_IDX_IS_DWORDS      : boolean  := false
    );
    port (
        clk             : in  std_logic;
        rst             : in  std_logic;

        -- Trigger interface (from core)
        trigger_valid   : in  std_logic;
        trigger_ready   : out std_logic;
        trigger_addr    : in  std_logic_vector(G_ADDR_WIDTH-1 downto 0);
        trigger_max_idx : in  std_logic_vector(G_MAX_IDX_WIDTH-1 downto 0);

        -- Done pulse (to core)
        done            : out std_logic;
        done_error      : out std_logic;

        -- DMEM read port
        dmem_rd_addr    : out std_logic_vector(G_MEM_ADDR_WIDTH-1 downto 0);
        dmem_rd_data    : in  std_logic_vector(G_DATA_WIDTH-1 downto 0);
        dmem_base       : in  std_logic_vector(G_MEM_ADDR_WIDTH-1 downto 0);

        -- DMA write channel (active when G_USE_BURST_SPLITTER = false)
        dma_req         : out std_logic;
        dma_addr        : out std_logic_vector(G_ADDR_WIDTH-1 downto 0);
        dma_len         : out std_logic_vector(7 downto 0);
        dma_grant       : in  std_logic;
        dma_wr_data     : out std_logic_vector(G_DATA_WIDTH-1 downto 0);
        dma_wr_strb     : out std_logic_vector(G_DATA_WIDTH/8-1 downto 0);
        dma_wr_valid    : out std_logic;
        dma_wr_last     : out std_logic;
        dma_wr_ready    : in  std_logic;
        dma_wr_resp_err : in  std_logic;

        -- DMA write channel (active when G_USE_BURST_SPLITTER = true)
        dma_req_valid   : out std_logic;
        dma_req_addr    : out std_logic_vector(G_ADDR_WIDTH-1 downto 0);
        dma_req_len     : out std_logic_vector(8 downto 0);
        dma_req_ready   : in  std_logic;
        dma_data_valid  : out std_logic;
        dma_data        : out std_logic_vector(G_DATA_WIDTH-1 downto 0);
        dma_data_last   : out std_logic;
        dma_data_ready  : in  std_logic;
        dma_bresp_valid : in  std_logic;
        dma_bresp_error : in  std_logic;
        dma_bresp_ready : out std_logic
    );
end entity dmem_dma_engine;

architecture rtl of dmem_dma_engine is

    constant DATA_BYTES : positive := G_DATA_WIDTH / 8;

    signal dmem_base_r : unsigned(G_MEM_ADDR_WIDTH-1 downto 0) := (others => '0');
    signal rom_idx     : unsigned(G_MAX_IDX_WIDTH-1 downto 0)  := (others => '0');

begin

    ---------------------------------------------------------------------------
    -- DMEM read address: base + rom_idx * (DATA_WIDTH/32)
    ---------------------------------------------------------------------------
    dmem_rd_addr <= std_logic_vector(dmem_base_r +
                    resize(rom_idx & "00", G_MEM_ADDR_WIDTH));

    ---------------------------------------------------------------------------
    -- Mode A: No burst splitter (AHCI path)
    ---------------------------------------------------------------------------
    gen_no_splitter : if not G_USE_BURST_SPLITTER generate

        type state_t is (
            ST_IDLE,
            ST_REQ,
            ST_PRIME,
            ST_LOAD,
            ST_STREAM,
            ST_DONE
        );

        signal state      : state_t := ST_IDLE;
        signal addr_r     : std_logic_vector(G_ADDR_WIDTH-1 downto 0) := (others => '0');
        signal beats_r    : unsigned(G_MAX_IDX_WIDTH downto 0) := (others => '0');
        signal last_strb_r: std_logic_vector(G_DATA_WIDTH/8-1 downto 0) := (others => '1');
        signal last_beat_r: std_logic := '0';
        signal err_latch  : std_logic := '0';

    begin

        -- Tie off burst-splitter ports
        dma_req_valid   <= '0';
        dma_req_addr    <= (others => '0');
        dma_req_len     <= (others => '0');
        dma_data_valid  <= '0';
        dma_data        <= (others => '0');
        dma_data_last   <= '0';
        dma_bresp_ready <= '0';

        process(clk)
            variable total_beats_v : unsigned(G_MAX_IDX_WIDTH downto 0);
            variable dw_lower_v    : unsigned(1 downto 0);
        begin
            if rising_edge(clk) then
                if rst = '1' then
                    state         <= ST_IDLE;
                    trigger_ready <= '0';
                    done          <= '0';
                    done_error    <= '0';
                    dma_req       <= '0';
                    dma_addr      <= (others => '0');
                    dma_len       <= (others => '0');
                    dma_wr_data   <= (others => '0');
                    dma_wr_strb   <= (others => '1');
                    dma_wr_valid  <= '0';
                    dma_wr_last   <= '0';
                    last_beat_r   <= '0';
                    err_latch     <= '0';
                    dmem_base_r   <= (others => '0');
                    rom_idx       <= (others => '0');
                else
                    done       <= '0';
                    done_error <= '0';

                    case state is
                        when ST_IDLE =>
                            trigger_ready <= '1';
                            dma_wr_valid  <= '0';
                            dma_wr_last   <= '0';
                            dma_req       <= '0';
                            last_beat_r   <= '0';
                            err_latch     <= '0';

                            if trigger_valid = '1' and trigger_ready = '1' then
                                addr_r <= trigger_addr;
                                dmem_base_r <= unsigned(dmem_base);
                                rom_idx <= (others => '0');

                                if G_IDX_IS_DWORDS then
                                    -- trigger_max_idx = dword count
                                    -- beats = ceil(dwords / 4)
                                    -- Shift right by 2 for upper bits
                                    total_beats_v := resize(
                                        shift_right(unsigned(trigger_max_idx),2),
                                        G_MAX_IDX_WIDTH+1);
                                    dw_lower_v := unsigned(trigger_max_idx(1 downto 0));
                                    if dw_lower_v /= 0 then
                                        total_beats_v := total_beats_v + 1;
                                    end if;
                                    if total_beats_v = 0 then
                                        total_beats_v := to_unsigned(1, G_MAX_IDX_WIDTH+1);
                                    end if;

                                    -- WSTRB for last beat
                                    case trigger_max_idx(1 downto 0) is
                                        when "00" => last_strb_r <= x"FFFF";
                                        when "01" => last_strb_r <= x"000F";
                                        when "10" => last_strb_r <= x"00FF";
                                        when others => last_strb_r <= x"0FFF";
                                    end case;

                                    -- dma_len passes dword count for backward compat
                                    dma_len <= std_logic_vector(
                                        resize(unsigned(trigger_max_idx), 8));
                                else
                                    -- trigger_max_idx = last beat index
                                    total_beats_v := resize(
                                        unsigned(trigger_max_idx), G_MAX_IDX_WIDTH+1) + 1;
                                    last_strb_r <= (others => '1');
                                    dma_len <= std_logic_vector(
                                        resize(unsigned(trigger_max_idx), 8));
                                end if;

                                beats_r <= total_beats_v;
                                dma_addr <= trigger_addr;
                                dma_req <= '1';
                                trigger_ready <= '0';
                                state <= ST_REQ;
                            end if;

                        when ST_REQ =>
                            if dma_grant = '1' then
                                dma_req <= '0';
                                -- rom_idx=0 address already on bus; wait 1 cycle
                                -- for sync DMEM read
                                state <= ST_PRIME;
                            end if;

                        -- Wait 1 cycle for synchronous DMEM read to complete
                        when ST_PRIME =>
                            state <= ST_LOAD;

                        when ST_LOAD =>
                            -- dmem_rd_data is valid for current rom_idx
                            dma_wr_valid <= '1';
                            dma_wr_data <= dmem_rd_data;

                            if beats_r = 1 then
                                dma_wr_strb <= last_strb_r;
                                dma_wr_last <= '1';
                                last_beat_r <= '1';
                            elsif rom_idx + 1 >= beats_r then
                                dma_wr_strb <= last_strb_r;
                                dma_wr_last <= '1';
                                last_beat_r <= '1';
                            else
                                dma_wr_strb <= (others => '1');
                                dma_wr_last <= '0';
                                -- Pre-advance rom_idx for next beat's sync read
                                rom_idx <= rom_idx + 1;
                            end if;
                            state <= ST_STREAM;

                        when ST_STREAM =>
                            if dma_wr_resp_err = '1' then
                                err_latch <= '1';
                            end if;

                            if dma_wr_valid = '1' and dma_wr_ready = '1' then
                                if last_beat_r = '1' then
                                    dma_wr_valid <= '0';
                                    dma_wr_last  <= '0';
                                    state <= ST_DONE;
                                else
                                    -- Next beat: rom_idx was advanced in ST_LOAD
                                    -- or previous ST_LOAD. Sync read data for
                                    -- that idx is valid (set >= 2 edges ago).
                                    dma_wr_valid <= '0';
                                    state <= ST_LOAD;
                                end if;
                            end if;

                        when ST_DONE =>
                            done <= '1';
                            if dma_wr_resp_err = '1' then
                                err_latch <= '1';
                            end if;
                            done_error <= err_latch or dma_wr_resp_err;
                            state <= ST_IDLE;

                        when others =>
                            state <= ST_IDLE;
                    end case;
                end if;
            end if;
        end process;

    end generate gen_no_splitter;

    ---------------------------------------------------------------------------
    -- Mode B: With burst splitter (NVMe path)
    ---------------------------------------------------------------------------
    gen_with_splitter : if G_USE_BURST_SPLITTER generate

        type state_t is (
            ST_IDLE,
            ST_PRIME,
            ST_LOAD,
            ST_STREAM,
            ST_WAIT_DONE
        );

        signal state            : state_t := ST_IDLE;
        signal addr_r           : std_logic_vector(G_ADDR_WIDTH-1 downto 0) := (others => '0');
        signal rom_max_r        : unsigned(G_MAX_IDX_WIDTH-1 downto 0) := (others => '0');
        signal last_beat_r      : std_logic := '0';

        signal split_req_valid  : std_logic := '0';
        signal split_req_ready  : std_logic;
        signal split_data_valid : std_logic := '0';
        signal split_data_ready : std_logic;
        signal split_data       : std_logic_vector(G_DATA_WIDTH-1 downto 0) := (others => '0');
        signal split_done       : std_logic;
        signal split_error      : std_logic;
        signal total_beats_r    : std_logic_vector(15 downto 0) := (others => '0');

    begin

        -- Tie off req/grant ports
        dma_req      <= '0';
        dma_addr     <= (others => '0');
        dma_len      <= (others => '0');
        dma_wr_data  <= (others => '0');
        dma_wr_strb  <= (others => '1');
        dma_wr_valid <= '0';
        dma_wr_last  <= '0';

        u_splitter : entity work.axi_burst_splitter
            generic map (
                G_ADDR_WIDTH => G_ADDR_WIDTH,
                G_DATA_BYTES => DATA_BYTES,
                G_MAX_BURST  => 256
            )
            port map (
                clk            => clk,
                rst            => rst,
                up_req_valid   => split_req_valid,
                up_req_ready   => split_req_ready,
                up_req_addr    => addr_r,
                up_req_beats   => total_beats_r,
                up_data_valid  => split_data_valid,
                up_data_ready  => split_data_ready,
                up_data        => split_data,
                up_done        => split_done,
                up_error       => split_error,
                dn_req_valid   => dma_req_valid,
                dn_req_ready   => dma_req_ready,
                dn_req_addr    => dma_req_addr,
                dn_req_len     => dma_req_len,
                dn_data_valid  => dma_data_valid,
                dn_data_ready  => dma_data_ready,
                dn_data        => dma_data,
                dn_data_last   => dma_data_last,
                dn_bresp_valid => dma_bresp_valid,
                dn_bresp_error => dma_bresp_error,
                dn_bresp_ready => dma_bresp_ready
            );

        process(clk)
        begin
            if rising_edge(clk) then
                if rst = '1' then
                    state <= ST_IDLE;
                    addr_r <= (others => '0');
                    dmem_base_r <= (others => '0');
                    rom_max_r <= (others => '0');
                    rom_idx <= (others => '0');
                    trigger_ready <= '0';
                    split_req_valid <= '0';
                    split_data_valid <= '0';
                    split_data <= (others => '0');
                    total_beats_r <= (others => '0');
                    last_beat_r <= '0';
                    done <= '0';
                    done_error <= '0';
                else
                    done <= '0';
                    done_error <= '0';

                    case state is
                        when ST_IDLE =>
                            trigger_ready <= '1';
                            split_data_valid <= '0';
                            split_req_valid <= '0';
                            last_beat_r <= '0';

                            if trigger_valid = '1' and trigger_ready = '1' then
                                addr_r <= trigger_addr;
                                dmem_base_r <= unsigned(dmem_base);
                                rom_max_r <= unsigned(trigger_max_idx);
                                rom_idx <= (others => '0');
                                total_beats_r <= std_logic_vector(
                                    resize(unsigned(trigger_max_idx), 16) + 1);
                                trigger_ready <= '0';

                                split_req_valid <= '1';
                                -- rom_idx=0 address on bus; wait for sync read
                                state <= ST_PRIME;
                            end if;

                        -- Wait for req handshake + 1 cycle for sync DMEM read
                        when ST_PRIME =>
                            if split_req_valid = '1' and split_req_ready = '1' then
                                split_req_valid <= '0';
                            end if;

                            if split_req_valid = '0' or split_req_ready = '1' then
                                split_req_valid <= '0';
                                state <= ST_LOAD;
                            end if;

                        when ST_LOAD =>
                            -- dmem_rd_data is valid for current rom_idx
                            split_data_valid <= '1';
                            split_data <= dmem_rd_data;
                            if rom_idx = rom_max_r then
                                last_beat_r <= '1';
                            else
                                -- Pre-advance for next beat's sync read
                                rom_idx <= rom_idx + 1;
                            end if;
                            state <= ST_STREAM;

                        when ST_STREAM =>
                            if split_data_valid = '1' and split_data_ready = '1' then
                                if last_beat_r = '1' then
                                    split_data_valid <= '0';
                                    state <= ST_WAIT_DONE;
                                else
                                    -- Next beat: rom_idx was advanced in ST_LOAD.
                                    -- Sync read data valid (set >= 2 edges ago).
                                    split_data_valid <= '0';
                                    state <= ST_LOAD;
                                end if;
                            end if;

                            if split_done = '1' then
                                done <= '1';
                                done_error <= split_error;
                                split_data_valid <= '0';
                                state <= ST_IDLE;
                            end if;

                        when ST_WAIT_DONE =>
                            split_data_valid <= '0';

                            if split_done = '1' then
                                done <= '1';
                                done_error <= split_error;
                                state <= ST_IDLE;
                            end if;

                        when others =>
                            state <= ST_IDLE;
                    end case;
                end if;
            end if;
        end process;

    end generate gen_with_splitter;

end architecture rtl;
