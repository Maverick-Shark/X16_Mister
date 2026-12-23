# X16 keeps the original toggle synchronizers between CPU, pixel and
# memory domains. The Cyclone V DPS IP names its counters differently
# from the DE10 generic PLL. C1 is the unused audio master clock.
set_clock_groups -asynchronous \
    -group [get_clocks {*|pll|pll_inst|altera_pll_i|*|counter[0].output_counter|divclk}] \
    -group [get_clocks {*|pll|pll_inst|altera_pll_i|*|counter[2].output_counter|divclk}] \
    -group [get_clocks {*|pll|pll_inst|altera_pll_i|*|counter[3].output_counter|divclk}]
# The capture clock is swept across the eye at startup. Its relationship
# to the 100 MHz system clock cannot be modelled as a static phase.
set_false_path -from [get_clocks {*|pll|pll_inst|altera_pll_i|*|counter[4].output_counter|divclk}]
