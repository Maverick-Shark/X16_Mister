// jyv 2026-07-07: the X16 core PLL (50 MHz ref -> 25 / 12.5 / 8 / 100 MHz).
// Plain altera_pll instantiation, portable across Quartus 17.0 - 24.1;
// relocated to rtl/pll/ as the single PLL for every toolchain version
// (the old root pll.qip was 24.1-generated metadata that Quartus 17.0.x
// could not consume -- community "pll_0002 is missing" build failures).
`timescale 1ns/10ps
module  pll_0002(

	// interface 'refclk'
	input wire refclk,

	// interface 'reset'
	input wire rst,

	// interface 'outclk0'
	output wire outclk_0,

	// interface 'outclk1'
	output wire outclk_1,

	// interface 'outclk2'
	output wire outclk_2,

	// interface 'outclk3'
	output wire outclk_3,

`ifdef MISTER_CHAMELEON96
    output wire outclk_4,
    input wire phase_en, updn,
    input wire [4:0] cntsel,
    output wire phase_done,
`endif
	// interface 'locked'
	output wire locked
);

	altera_pll #(
		.fractional_vco_multiplier("false"),
		.reference_clock_frequency("50.0 MHz"),
		.operation_mode("direct"),
`ifdef MISTER_CHAMELEON96
		.number_of_clocks(5),
`else
		.number_of_clocks(4),
`endif
		.output_clock_frequency0("25.000000 MHz"),
		.phase_shift0("0 ps"),
		.duty_cycle0(50),
		.output_clock_frequency1("12.500000 MHz"),
		.phase_shift1("0 ps"),
		.duty_cycle1(50),
		.output_clock_frequency2("8.000000 MHz"),
		.phase_shift2("0 ps"),
		.duty_cycle2(50),
		.output_clock_frequency3("100.000000 MHz"),
		.phase_shift3("0 ps"),
		.duty_cycle3(50),
`ifdef MISTER_CHAMELEON96
		.output_clock_frequency4("100 MHz"),
		.phase_shift4("1563 ps"),
`else
		.output_clock_frequency4("0 MHz"),
		.phase_shift4("0 ps"),
`endif
		.duty_cycle4(50),
		.output_clock_frequency5("0 MHz"),
		.phase_shift5("0 ps"),
		.duty_cycle5(50),
		.output_clock_frequency6("0 MHz"),
		.phase_shift6("0 ps"),
		.duty_cycle6(50),
		.output_clock_frequency7("0 MHz"),
		.phase_shift7("0 ps"),
		.duty_cycle7(50),
		.output_clock_frequency8("0 MHz"),
		.phase_shift8("0 ps"),
		.duty_cycle8(50),
		.output_clock_frequency9("0 MHz"),
		.phase_shift9("0 ps"),
		.duty_cycle9(50),
		.output_clock_frequency10("0 MHz"),
		.phase_shift10("0 ps"),
		.duty_cycle10(50),
		.output_clock_frequency11("0 MHz"),
		.phase_shift11("0 ps"),
		.duty_cycle11(50),
		.output_clock_frequency12("0 MHz"),
		.phase_shift12("0 ps"),
		.duty_cycle12(50),
		.output_clock_frequency13("0 MHz"),
		.phase_shift13("0 ps"),
		.duty_cycle13(50),
		.output_clock_frequency14("0 MHz"),
		.phase_shift14("0 ps"),
		.duty_cycle14(50),
		.output_clock_frequency15("0 MHz"),
		.phase_shift15("0 ps"),
		.duty_cycle15(50),
		.output_clock_frequency16("0 MHz"),
		.phase_shift16("0 ps"),
		.duty_cycle16(50),
		.output_clock_frequency17("0 MHz"),
		.phase_shift17("0 ps"),
		.duty_cycle17(50),
`ifdef MISTER_CHAMELEON96
        // Explicit Cyclone V DPS mode is required to route the scan ports.
        // 50 MHz * 16 = 800 MHz. C0..4 divide by 32, 64, 100, 8, 8.
        // C4 starts 1 + 2/8 VCO periods late (1.5625 ns).
        .pll_type("Cyclone V"), .pll_subtype("DPS"),
        .m_cnt_hi_div(8), .m_cnt_lo_div(8),
        .n_cnt_hi_div(256), .n_cnt_lo_div(256), .n_cnt_bypass_en("true"),
        .c_cnt_hi_div0(16), .c_cnt_lo_div0(16),
        .c_cnt_hi_div1(32), .c_cnt_lo_div1(32),
        .c_cnt_hi_div2(50), .c_cnt_lo_div2(50),
        .c_cnt_hi_div3(4), .c_cnt_lo_div3(4),
        .c_cnt_hi_div4(4), .c_cnt_lo_div4(4),
        .c_cnt_prst4(2), .c_cnt_ph_mux_prst4(2),
        .pll_vco_div(1), .pll_cp_current(30), .pll_bwctrl(2000),
        .pll_output_clk_frequency("800.000000 MHz"),
        .pll_fractional_division("0"),
        .mimic_fbclk_type("gclk"), .pll_fbclk_mux_2("m_cnt"),
        .pll_slf_rst("true")
`else
		.pll_type("General"),
		.pll_subtype("General")
`endif
	) altera_pll_i (
		.rst	(rst),
`ifdef MISTER_CHAMELEON96
        .outclk ({outclk_4, outclk_3, outclk_2, outclk_1, outclk_0}),
        .scanclk(refclk), .cntsel(cntsel), .phase_en(phase_en),
        .updn(updn), .phase_done(phase_done),
`else
		.outclk	({outclk_3, outclk_2, outclk_1, outclk_0}),
`endif
		.locked	(locked),
		.fboutclk	( ),
		.fbclk	(1'b0),
		.refclk	(refclk)
	);
endmodule

