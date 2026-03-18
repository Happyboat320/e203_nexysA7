`timescale 1ns / 1ps

module e203_top_nexys(
  input wire CLK100MHZ,//GCLK-W19
  input wire ck_rst, // 连接到板上的复位按钮，低电平有效
  input wire uart_sel_sw, // 0: UART0 -> phy UART, 1: UART1 -> phy UART

  inout wire [17:16] gpioA,

  // JD (used for JTAG connection)
  inout wire mcu_TDO,//MCU_TDO-N17
  inout wire mcu_TCK,//MCU_TCK-P15 
  inout wire mcu_TDI,//MCU_TDI-T18
  inout wire mcu_TMS//MCU_TMS-P17

);

  wire mmcm_locked;
  wire hfxoscen;
  wire lfxoscen;

  wire dut_io_pads_jtag_TCK_i_ival;
  wire dut_io_pads_jtag_TMS_i_ival;
  wire dut_io_pads_jtag_TMS_o_oval;
  wire dut_io_pads_jtag_TMS_o_oe;
  wire dut_io_pads_jtag_TMS_o_ie;
  wire dut_io_pads_jtag_TMS_o_pue;
  wire dut_io_pads_jtag_TMS_o_ds;
  wire dut_io_pads_jtag_TDI_i_ival;
  wire dut_io_pads_jtag_TDO_o_oval;
  wire dut_io_pads_jtag_TDO_o_oe;

  wire [31:0] dut_io_pads_gpioA_i_ival;
  wire [31:0] dut_io_pads_gpioA_o_oval;
  wire [31:0] dut_io_pads_gpioA_o_oe;
  wire [31:0] dut_io_pads_gpioB_o_oval;
  wire [31:0] dut_io_pads_gpioB_o_oe;
  wire [31:0] dut_io_pads_gpioB_i_ival_mux;
  wire uart_phy_rxd_i;
  wire uart_phy_txd_i;
  wire uart_phy_txd_oval;
  wire uart_phy_txd_oe;

  // wire dut_io_pads_qspi0_sck_o_oval;
  // wire dut_io_pads_qspi0_cs_0_o_oval;
  // wire dut_io_pads_qspi0_dq_0_i_ival;
  // wire dut_io_pads_qspi0_dq_0_o_oval;
  // wire dut_io_pads_qspi0_dq_0_o_oe;
  // wire dut_io_pads_qspi0_dq_1_i_ival;
  // wire dut_io_pads_qspi0_dq_1_o_oval;
  // wire dut_io_pads_qspi0_dq_1_o_oe;
  // wire dut_io_pads_qspi0_dq_2_i_ival;
  // wire dut_io_pads_qspi0_dq_2_o_oval;
  // wire dut_io_pads_qspi0_dq_2_o_oe;
  // wire dut_io_pads_qspi0_dq_3_i_ival;
  // wire dut_io_pads_qspi0_dq_3_o_oval;
  // wire dut_io_pads_qspi0_dq_3_o_oe;


  // wire dut_io_pads_aon_erst_n_i_ival;
  // wire dut_io_pads_aon_pmu_dwakeup_n_i_ival;
  // wire dut_io_pads_aon_pmu_vddpaden_o_oval;
  // wire dut_io_pads_aon_pmu_padrst_o_oval ;
  wire dut_io_pads_bootrom_n_i_ival;
  wire dut_io_pads_dbgmode0_n_i_ival;
  wire dut_io_pads_dbgmode1_n_i_ival;
  wire dut_io_pads_dbgmode2_n_i_ival;
  wire dut_io_pads_aon_pmu_dwakeup_n_i_ival;
  wire dut_io_pads_qspi0_dq_0_i_ival;
  wire dut_io_pads_qspi0_dq_1_i_ival;
  wire dut_io_pads_qspi0_dq_2_i_ival;
  wire dut_io_pads_qspi0_dq_3_i_ival;

  //=================================================
  // Clock & Reset
  wire clk_16M;
  wire clk32768kHz;
  wire clk_8388;
    // 调用 Vivado Clocking Wizard: 100MHz -> 16MHz
    clk_wiz_0 u_clk (
        .clk_in1  (CLK100MHZ),
        .clk_out1 (clk_16M),
        .clk_out2 (clk_8388),
        .resetn   (ck_rst),
        .locked   (mmcm_locked)
    );
    
      clkdivider rtc_clk_gen(
    .clk         (clk_8388   ),//generate 32.768KHz
    .reset       (~mmcm_locked),
    .clk_out     (clk32768kHz)
    );

    // 额外分频到肉眼可见的闪烁频率，便于板上观察主时钟是否正常
    // reg [23:0] led_div;
    // always @(posedge clk_16M or negedge ck_rst) begin
    //     if (!ck_rst) begin
    //         led_div <= 24'd0;
    //     end else begin
    //         led_div <= led_div + 24'd1;
    //     end
    // end

    // assign LED[0] = led_div[23];
    // assign LED[1] = mmcm_locked;
    // assign LED[2] = dut_io_pads_gpioA_o_oval[17];

  //=================================================
  // SPI0 Interface
    // wire [3:0] qspi0_ui_dq_o; 
    // wire [3:0] qspi0_ui_dq_oe;
    // wire [3:0] qspi0_ui_dq_i;
    // PULLUP qspi0_pullup[3:0]
    // (
    //     .O(qspi0_dq)
    // );
    // IOBUF qspi0_iobuf[3:0]
    // (
    //     .IO(qspi0_dq),
    //     .O(qspi0_ui_dq_i),
    //     .I(qspi0_ui_dq_o),
    //     .T(~qspi0_ui_dq_oe)
    // );

//=================================================
//UART0
// 原始直连写法，保留作参考：
// IOBUF #(.DRIVE (12), .IBUF_LOW_PWR("TRUE"),.IOSTANDARD ("DEFAULT"),.SLEW ("SLOW"))
// gpioA_iobuf[17:16]
// (
//   .O  (dut_io_pads_gpioA_i_ival[17:16]),
//   .IO (gpioA[17:16]),
//   .I  (dut_io_pads_gpioA_o_oval[17:16]),
//   .T  (~dut_io_pads_gpioA_o_oe[17:16])
// );

  assign uart_phy_txd_oval = uart_sel_sw ? dut_io_pads_gpioB_o_oval[17] : dut_io_pads_gpioA_o_oval[17];
  assign uart_phy_txd_oe   = uart_sel_sw ? dut_io_pads_gpioB_o_oe[17]   : dut_io_pads_gpioA_o_oe[17];

  // 物理 RX 仍然从 gpioA[16] 进入，同时镜像给 GPIOB[16] 供 UART1 使用。
  IOBUF #(.DRIVE (12), .IBUF_LOW_PWR("TRUE"),.IOSTANDARD ("DEFAULT"),.SLEW ("SLOW"))
  gpioA_uart_rxd_iobuf
  (
    .O  (uart_phy_rxd_i),
    .IO (gpioA[16]),
    .I  (1'b0),
    .T  (1'b1)
  );

  // 物理 TX 在这里完成 UART0/UART1 二选一后再上板，避免双驱动。
  IOBUF #(.DRIVE (12), .IBUF_LOW_PWR("TRUE"),.IOSTANDARD ("DEFAULT"),.SLEW ("SLOW"))
  gpioA_uart_txd_iobuf
  (
    .O  (uart_phy_txd_i),
    .IO (gpioA[17]),
    .I  (uart_phy_txd_oval),
    .T  (~uart_phy_txd_oe)
  );

  assign dut_io_pads_gpioA_i_ival[31:18] = 14'b0;
  assign dut_io_pads_gpioA_i_ival[17]    = uart_phy_txd_i;
  assign dut_io_pads_gpioA_i_ival[16]    = uart_phy_rxd_i;
  assign dut_io_pads_gpioA_i_ival[15:0]  = 16'b0;
  assign dut_io_pads_gpioB_i_ival_mux    = {15'b0, uart_phy_rxd_i, 16'b0};
//=================================================
  // JTAG IOBUFs

  wire iobuf_jtag_TCK_o;
  IOBUF
  #(
    .DRIVE(12),
    .IBUF_LOW_PWR("TRUE"),
    .IOSTANDARD("DEFAULT"),
    .SLEW("SLOW")
  )
  IOBUF_jtag_TCK
  (
    .O(iobuf_jtag_TCK_o),
    .IO(mcu_TCK),
    .I(1'b0),
    .T(1'b1)
  );
  assign dut_io_pads_jtag_TCK_i_ival = iobuf_jtag_TCK_o ;
  PULLUP pullup_TCK (.O(mcu_TCK));

  wire iobuf_jtag_TMS_o;
  IOBUF
  #(
    .DRIVE(12),
    .IBUF_LOW_PWR("TRUE"),
    .IOSTANDARD("DEFAULT"),
    .SLEW("SLOW")
  )
  IOBUF_jtag_TMS
  (
    .O(iobuf_jtag_TMS_o),
    .IO(mcu_TMS),
    .I(1'b0),
    .T(1'b1)
  );
  assign dut_io_pads_jtag_TMS_i_ival = iobuf_jtag_TMS_o;
  PULLUP pullup_TMS (.O(mcu_TMS));

  wire iobuf_jtag_TDI_o;
  IOBUF
  #(
    .DRIVE(12),
    .IBUF_LOW_PWR("TRUE"),
    .IOSTANDARD("DEFAULT"),
    .SLEW("SLOW")
  )
  IOBUF_jtag_TDI
  (
    .O(iobuf_jtag_TDI_o),
    .IO(mcu_TDI),
    .I(1'b0),
    .T(1'b1)
  );
  assign dut_io_pads_jtag_TDI_i_ival = iobuf_jtag_TDI_o;
  PULLUP pullup_TDI (.O(mcu_TDI));

  wire iobuf_jtag_TDO_o;
  IOBUF
  #(
    .DRIVE(12),
    .IBUF_LOW_PWR("TRUE"),
    .IOSTANDARD("DEFAULT"),
    .SLEW("SLOW")
  )
  IOBUF_jtag_TDO
  (
    .O(iobuf_jtag_TDO_o),
    .IO(mcu_TDO),
    .I(dut_io_pads_jtag_TDO_o_oval),
    .T(~dut_io_pads_jtag_TDO_o_oe)
  );
    
  //wire iobuf_jtag_TRST_n_o;
  //IOBUF
  //#(
  //  .DRIVE(12),
  //  .IBUF_LOW_PWR("TRUE"),
  //  .IOSTANDARD("DEFAULT"),
  //  .SLEW("SLOW")
  //)

  //=================================================
  // Assignment of IOBUF "IO" pins to package pins

  // Pins IO0-IO13
  // Shield header row 0: PD0-PD7

  // Use the LEDs for some more useful debugging things.
  // assign pmu_paden  = dut_io_pads_aon_pmu_vddpaden_o_oval;  
  // assign pmu_padrst = dut_io_pads_aon_pmu_padrst_o_oval;		

  // model select
  assign dut_io_pads_bootrom_n_i_ival  = 1'b0;   //
  assign dut_io_pads_dbgmode0_n_i_ival = 1'b1;
  assign dut_io_pads_dbgmode1_n_i_ival = 1'b1;
  assign dut_io_pads_dbgmode2_n_i_ival = 1'b1;
  assign dut_io_pads_aon_pmu_dwakeup_n_i_ival = 1'b1;
  // 原始写法保留作参考：
  // assign dut_io_pads_gpioB_i_ival = 32'b0;
  assign dut_io_pads_qspi0_dq_0_i_ival = 1'b1;
  assign dut_io_pads_qspi0_dq_1_i_ival = 1'b1;
  assign dut_io_pads_qspi0_dq_2_i_ival = 1'b1;
  assign dut_io_pads_qspi0_dq_3_i_ival = 1'b1;
  assign hfxoscen = 1'b1;
  assign lfxoscen = 1'b1;
  //

  e203_soc_top dut
  (
    .hfextclk(clk_16M),
    .hfxoscen(hfxoscen),

    .lfextclk(clk32768kHz), 
    .lfxoscen(lfxoscen),

    
    .io_pads_jtag_TCK_i_ival(dut_io_pads_jtag_TCK_i_ival),
    .io_pads_jtag_TMS_i_ival(dut_io_pads_jtag_TMS_i_ival),
    .io_pads_jtag_TDI_i_ival(dut_io_pads_jtag_TDI_i_ival),
    .io_pads_jtag_TDO_o_oval(dut_io_pads_jtag_TDO_o_oval),
    .io_pads_jtag_TDO_o_oe  (dut_io_pads_jtag_TDO_o_oe),

    .io_pads_gpioA_i_ival(dut_io_pads_gpioA_i_ival),
    .io_pads_gpioA_o_oval(dut_io_pads_gpioA_o_oval),
    .io_pads_gpioA_o_oe  (dut_io_pads_gpioA_o_oe),

    // 原始写法保留作参考：
    // .io_pads_gpioB_i_ival(dut_io_pads_gpioB_i_ival),
    // .io_pads_gpioB_o_oval(),
    // .io_pads_gpioB_o_oe  (),
    .io_pads_gpioB_i_ival(dut_io_pads_gpioB_i_ival_mux),
    .io_pads_gpioB_o_oval(dut_io_pads_gpioB_o_oval),
    .io_pads_gpioB_o_oe  (dut_io_pads_gpioB_o_oe),

    .io_pads_qspi0_sck_o_oval (),
    .io_pads_qspi0_cs_0_o_oval(),
    .io_pads_qspi0_dq_0_i_ival(dut_io_pads_qspi0_dq_0_i_ival),
    .io_pads_qspi0_dq_0_o_oval(),
    .io_pads_qspi0_dq_0_o_oe  (),
    .io_pads_qspi0_dq_1_i_ival(dut_io_pads_qspi0_dq_1_i_ival),
    .io_pads_qspi0_dq_1_o_oval(),
    .io_pads_qspi0_dq_1_o_oe  (),
    .io_pads_qspi0_dq_2_i_ival(dut_io_pads_qspi0_dq_2_i_ival),
    .io_pads_qspi0_dq_2_o_oval(),
    .io_pads_qspi0_dq_2_o_oe  (),
    .io_pads_qspi0_dq_3_i_ival(dut_io_pads_qspi0_dq_3_i_ival),
    .io_pads_qspi0_dq_3_o_oval(),
    .io_pads_qspi0_dq_3_o_oe  (),


       // Note: this is the real SoC top level reset signal
    .io_pads_aon_pmu_dwakeup_n_i_ival(dut_io_pads_aon_pmu_dwakeup_n_i_ival),
    .io_pads_aon_pmu_vddpaden_o_oval(), 
    .io_pads_aon_pmu_padrst_o_oval(),

    .io_pads_aon_erst_n_i_ival(ck_rst),
    .io_pads_bootrom_n_i_ival       (dut_io_pads_bootrom_n_i_ival),

    .io_pads_dbgmode0_n_i_ival       (dut_io_pads_dbgmode0_n_i_ival),
    .io_pads_dbgmode1_n_i_ival       (dut_io_pads_dbgmode1_n_i_ival),
    .io_pads_dbgmode2_n_i_ival       (dut_io_pads_dbgmode2_n_i_ival) 
  );

endmodule
