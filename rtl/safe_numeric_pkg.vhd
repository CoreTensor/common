-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- safe_numeric_pkg.vhd
-- Standard: VHDL-2008
-- Metavalue-safe numeric utilities (synthesizable).
-- safe_to_nat: returns 0 when input contains metavalues ('U','X','Z','W','-')

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package safe_numeric_pkg is
    function safe_to_nat(v : unsigned) return natural;
    function safe_to_nat(v : std_logic_vector) return natural;
end package safe_numeric_pkg;

package body safe_numeric_pkg is

    function safe_to_nat(v : unsigned) return natural is
    begin
        for i in v'range loop
            case v(i) is
                when '0' | '1' | 'L' | 'H' => null;
                when others => return 0;
            end case;
        end loop;
        return to_integer(v);
    end function;

    function safe_to_nat(v : std_logic_vector) return natural is
    begin
        for i in v'range loop
            case v(i) is
                when '0' | '1' | 'L' | 'H' => null;
                when others => return 0;
            end case;
        end loop;
        return to_integer(unsigned(v));
    end function;

end package body safe_numeric_pkg;
