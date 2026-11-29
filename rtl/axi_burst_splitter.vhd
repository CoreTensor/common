-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- axi_burst_splitter.vhd
-- Standard: VHDL-2008
-- Generic write-path burst splitter for AXI4 4KB boundary compliance.
-- Splits one logical transfer into multiple AXI-legal bursts
-- (respects 4KB boundary, max 256 beats per burst).
--
-- Sits between a DMA producer and an arbiter write channel.
-- Transparently passes data through (no buffering required).

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity axi_burst_splitter is
    generic (
        G_ADDR_WIDTH  : positive := 64;
        G_DATA_BYTES  : positive := 16;   -- 128-bit = 16 bytes
        G_MAX_BURST   : positive := 256   -- AXI4 max beats per burst
    );
    port (
        clk           : in  std_logic;
        rst           : in  std_logic;

        -- Upstream (from producer)
        up_req_valid  : in  std_logic;
        up_req_ready  : out std_logic;
        up_req_addr   : in  std_logic_vector(G_ADDR_WIDTH-1 downto 0);
        up_req_beats  : in  std_logic_vector(15 downto 0);  -- total beats (wider for large xfers)

        up_data_valid : in  std_logic;
        up_data_ready : out std_logic;
        up_data       : in  std_logic_vector(G_DATA_BYTES*8-1 downto 0);

        up_done       : out std_logic;      -- transfer complete
        up_error      : out std_logic;      -- any burst had error

        -- Downstream (to arbiter write channel)
        dn_req_valid  : out std_logic;
        dn_req_ready  : in  std_logic;
        dn_req_addr   : out std_logic_vector(G_ADDR_WIDTH-1 downto 0);
        dn_req_len    : out std_logic_vector(8 downto 0);   -- per-burst beat count

        dn_data_valid : out std_logic;
        dn_data_ready : in  std_logic;
        dn_data       : out std_logic_vector(G_DATA_BYTES*8-1 downto 0);
        dn_data_last  : out std_logic;

        dn_bresp_valid : in  std_logic;
        dn_bresp_error : in  std_logic;
        dn_bresp_ready : out std_logic
    );
end entity axi_burst_splitter;

architecture rtl of axi_burst_splitter is

    type state_t is (
        ST_IDLE,
        ST_CALC_BURST,
        ST_ISSUE_REQ,
        ST_STREAM_DATA,
        ST_WAIT_RESP,
        ST_DONE
    );

    signal state         : state_t := ST_IDLE;

    -- Transfer tracking
    signal cur_addr      : unsigned(G_ADDR_WIDTH-1 downto 0) := (others => '0');
    signal remain_beats  : unsigned(15 downto 0) := (others => '0');

    -- Current burst
    signal burst_beats   : unsigned(8 downto 0) := (others => '0');  -- beats in this burst
    signal burst_count   : unsigned(8 downto 0) := (others => '0');  -- beats sent so far

    -- Error accumulator
    signal error_r       : std_logic := '0';

    -- Registered control for ST_STREAM_DATA
    signal streaming_r   : std_logic := '0';  -- '1' while in ST_STREAM_DATA
    signal is_last_beat  : std_logic := '0';  -- '1' when presenting final beat of burst

begin

    ---------------------------------------------------------------------------
    -- Combinational data pass-through: must be outside clocked process so
    -- upstream data/valid are visible downstream in the SAME cycle.
    -- Note: streaming_r is cleared on the rising edge of the last handshake,
    -- which would kill these signals in the same delta cycle. So the
    -- state-based check (state = ST_STREAM_DATA) cannot be used here since
    -- it also updates on the same edge. Instead, streaming_r is cleared
    -- one cycle AFTER the last handshake (in ST_WAIT_RESP).
    ---------------------------------------------------------------------------
    dn_data       <= up_data       when streaming_r = '1' else (others => '0');
    dn_data_valid <= up_data_valid when streaming_r = '1' else '0';
    up_data_ready <= dn_data_ready when streaming_r = '1' else '0';
    dn_data_last  <= is_last_beat when streaming_r = '1' and up_data_valid = '1'
                                 else '0';

    process(clk)
        variable offset_in_page_v : unsigned(11 downto 0);
        variable bytes_to_boundary_v : unsigned(12 downto 0);
        variable beats_to_boundary_v : unsigned(12 downto 0);
        variable this_burst_v : unsigned(15 downto 0);
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state <= ST_IDLE;
                cur_addr <= (others => '0');
                remain_beats <= (others => '0');
                burst_beats <= (others => '0');
                burst_count <= (others => '0');
                error_r <= '0';
                streaming_r <= '0';
                is_last_beat <= '0';
                up_req_ready <= '0';
                up_done <= '0';
                up_error <= '0';
                dn_req_valid <= '0';
                dn_req_addr <= (others => '0');
                dn_req_len <= (others => '0');
                dn_bresp_ready <= '0';
            else
                -- Defaults
                up_done <= '0';
                up_error <= '0';

                case state is

                    when ST_IDLE =>
                        up_req_ready <= '1';
                        streaming_r <= '0';

                        if up_req_valid = '1' and up_req_ready = '1' then
                            cur_addr <= unsigned(up_req_addr);
                            remain_beats <= unsigned(up_req_beats);
                            error_r <= '0';
                            up_req_ready <= '0';

                            if unsigned(up_req_beats) = 0 then
                                -- Zero-beat transfer: immediately done
                                up_done <= '1';
                                state <= ST_IDLE;
                            else
                                state <= ST_CALC_BURST;
                            end if;
                        end if;

                    when ST_CALC_BURST =>
                        -- Calculate how many beats fit before 4KB boundary
                        offset_in_page_v := cur_addr(11 downto 0);
                        bytes_to_boundary_v := to_unsigned(4096, 13) -
                                               resize(offset_in_page_v, 13);
                        beats_to_boundary_v := shift_right(bytes_to_boundary_v,
                                                           -- log2(G_DATA_BYTES) for 16 = 4
                                                           4);

                        -- this_burst = min(remain, beats_to_boundary, G_MAX_BURST)
                        this_burst_v := remain_beats;
                        if this_burst_v > resize(beats_to_boundary_v, 16) then
                            this_burst_v := resize(beats_to_boundary_v, 16);
                        end if;
                        if this_burst_v > to_unsigned(G_MAX_BURST, 16) then
                            this_burst_v := to_unsigned(G_MAX_BURST, 16);
                        end if;

                        burst_beats <= resize(this_burst_v, 9);
                        burst_count <= (others => '0');
                        state <= ST_ISSUE_REQ;

                    when ST_ISSUE_REQ =>
                        -- Issue downstream request for this sub-burst
                        dn_req_valid <= '1';
                        dn_req_addr <= std_logic_vector(cur_addr);
                        dn_req_len <= std_logic_vector(burst_beats);

                        if dn_req_ready = '1' then
                            dn_req_valid <= '0';
                            streaming_r <= '1';
                            -- Single-beat burst: first beat is also last
                            if burst_beats = 1 then
                                is_last_beat <= '1';
                            else
                                is_last_beat <= '0';
                            end if;
                            state <= ST_STREAM_DATA;
                        end if;

                    when ST_STREAM_DATA =>
                        -- Data/valid/ready/last are driven combinationally above.
                        -- Here we only track beat count and state transitions.
                        -- Note: streaming_r stays '1' through the last handshake
                        -- so combinational outputs remain valid in the same delta.
                        -- It is cleared in ST_WAIT_RESP.
                        if up_data_valid = '1' and dn_data_ready = '1' then
                            burst_count <= burst_count + 1;
                            cur_addr <= cur_addr + G_DATA_BYTES;
                            remain_beats <= remain_beats - 1;

                            if burst_count + 1 = burst_beats then
                                -- Last beat of this sub-burst consumed
                                state <= ST_WAIT_RESP;
                            elsif burst_count + 2 = burst_beats then
                                -- Penultimate beat consumed; next is last
                                is_last_beat <= '1';
                            end if;
                        end if;

                    when ST_WAIT_RESP =>
                        streaming_r <= '0';
                        dn_bresp_ready <= '1';

                        if dn_bresp_valid = '1' and dn_bresp_ready = '1' then
                            dn_bresp_ready <= '0';
                            if dn_bresp_error = '1' then
                                error_r <= '1';
                            end if;

                            if remain_beats = 0 then
                                -- All bursts complete
                                state <= ST_DONE;
                            else
                                -- More bursts needed
                                state <= ST_CALC_BURST;
                            end if;
                        end if;

                    when ST_DONE =>
                        up_done <= '1';
                        up_error <= error_r;
                        state <= ST_IDLE;

                    when others =>
                        state <= ST_IDLE;

                end case;
            end if;
        end if;
    end process;

end architecture rtl;
