library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity pwm16 is
    port (
        clk     : in  std_logic;
        resetn  : in  std_logic;
        duty    : in  std_logic_vector(15 downto 0);
        pwm_out : out std_logic
    );
end entity;

architecture rtl of pwm16 is
    signal counter : unsigned(15 downto 0) := (others => '0');
begin
    process (clk, resetn)
    begin
        if resetn = '0' then
            counter <= (others => '0');
        elsif rising_edge(clk) then
            counter <= counter + 1;
        end if;
    end process;

    pwm_out <= '1' when counter < unsigned(duty) else '0';
end architecture;
