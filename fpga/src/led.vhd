library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity led is
    Port (
        sys_clk   : in  STD_LOGIC;
        sys_rst_n : in  STD_LOGIC;
        sda      : inout std_logic;
        scl      : inout std_logic;
        led2      : out STD_LOGIC;
        led3      : out STD_LOGIC;
        button    : in  STD_LOGIC;
        ledpwm    : out STD_LOGIC;
        led       : out STD_LOGIC_VECTOR(2 downto 0) -- 110 R, 101 B, 011 G
    );
end led;

architecture Behavioral of led is
    -- Internal signals tracking registers
    signal counter : unsigned(31 downto 0) := (others => '0');
    signal led_reg : std_logic_vector(2 downto 0) := "110";
    signal wI2C_SDA_DRIVE_LOW : std_logic;
    signal wI2C_DATA : std_logic_vector (7 downto 0);
    signal wI2C_DATA_WORD : std_logic_vector (15 downto 0);
    signal wPWM_OUT : std_logic;    
begin

    -- Drive the output port with the internal register
    led <= led_reg;

    -- Process 1: Counter and LED shifting logic
    process(sys_clk, sys_rst_n)
    begin
        if sys_rst_n = '0' then
            counter <= (others => '0');
            led_reg <= "110";
        elsif rising_edge(sys_clk) then
            if counter < 7000000 then
                counter <= counter + 1;
            else
                counter <= (others => '0');
                -- Rotates the bits left, matching your Verilog {led[1:0], led[2]}
                led_reg <= led_reg(1 downto 0) & led_reg(2);
            end if;
        end if;
    end process;

    -- Process 2: Button register logic
    -- process(sys_clk, sys_rst_n)
    -- begin
    --     if sys_rst_n = '0' then
    --         led2 <= '0';
    --         --led3 <= '0';
    --         --ledpwm <= '0';
    --     elsif rising_edge(sys_clk) then
    --         led2 <= button;
    --         --led3 <= not button;
    --         --ledpwm <= button; -- or some other logic for the PWM signal
    --     end if;
    -- end process;

    led3 <= not scl; -- Directly connect led3 to the scl signal for testing purposes
    led2 <= not sda; -- Directly connect led2 to the sda signal for testing purposes

    -- I2C slave on MKR D11 (SDA) and D12 (SCL).
    sda <= '0' when wI2C_SDA_DRIVE_LOW = '1' else 'Z';
    scl <= 'Z';

    u_i2c_slave: entity work.i2c_slave_byte
        generic map (
            SLAVE_ADDR => "1000010"
        )
        port map (
            clk => sys_clk,
            resetn => sys_rst_n,
            scl_i => scl,
            sda_i => sda,
            sda_drive_low => wI2C_SDA_DRIVE_LOW,
            data_byte => wI2C_DATA,
            data_word => wI2C_DATA_WORD
        );

    u_pwm: entity work.pwm16
        port map (
            clk => sys_clk,
            resetn => sys_rst_n,
            duty => wI2C_DATA_WORD,
            pwm_out => wPWM_OUT
        );

    -- Drive Arduino D8 from FPGA with PWM duty set over I2C.
    ledpwm <= wPWM_OUT;

end Behavioral;
