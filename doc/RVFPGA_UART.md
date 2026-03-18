# 将 RVFPGA UART16550 移植到 E203 UART1 的实施手册

本文档把“把 RVFPGA 中的 UART16550 移植到 E203 的 UART1，同时保留 UART0 原链路不动”这件事，整理成一份可以直接照着做的落地步骤。

本文按下面这条主线展开：

1. 保留 `UART0` 原实现不动。
2. 把 `UART1` 的内核换成 RVFPGA 的 `uart_top`。
3. 在板级顶层做一个 `2 选 1` 串口复用，让同一组物理串口针脚可以切到 `UART0` 或 `UART1`。
4. 通过 Vivado GUI 或 `build_project.tcl` 把新增源文件纳入工程。

## 1. 目标与边界

本次改造目标：

- 保留现有 `UART0` 数据通路，保证原串口链路持续可用。
- 在 `UART1` 位置接入 RVFPGA 的 `16550` 兼容 UART。
- 通过板上拨码开关，在同一组物理串口引脚上切换输出源：
  - `uart_sel_sw = 0` 时，物理串口连接 `UART0`
  - `uart_sel_sw = 1` 时，物理串口连接 `UART1`

本次改造不做的事情：

- 不改 `UART0` 的寄存器接口和软件驱动。
- 不改 `UART2`。
- 不修改 `PLIC/CLINT` 总体结构。
- 不改外部物理串口引脚位置，只在内部改连线。

## 2. 先看清当前工程现状

这一步很重要，因为后面的改动正好建立在当前工程的真实结构上。

### 2.1 当前顶层入口

工程有两个常用入口：

- Vivado 工程入口：`build/e203_nexys/e203_nexys.xpr`
- Vivado 重建脚本：`scripts/build_project.tcl`

板级顶层文件是：

- `src/e203_top_nexys.v`

约束文件是：

- `xdc/nexys_a7.xdc`

### 2.2 当前 E203 UART 结构

当前 `UART0` 和 `UART2` 都使用 E203 自带的 `apb_uart_sv`。

当前 `UART1` 这一段在 `src/e203/subsys/e203_subsys_perips.v` 中已经预留了完整的总线和 IO 信号，但真正的 `apb_uart_sv` 实例是注释掉的。也就是说：

- `UART1` 的 `ICB -> APB` 前半段已经有了
- `UART1` 的 `RX/TX` IOF 映射也已经有了
- 缺的是“真正的 UART1 内核”

这对移植很有利，因为你不需要从零搭 UART1 总线入口，只需要把 UART1 这块补完整。

### 2.3 当前顶层的串口和 GPIOB 状态

在 `src/e203_top_nexys.v` 中：

- 物理串口现在走的是 `gpioA[16]` 和 `gpioA[17]`
- `gpioA` 已经通过 `IOBUF` 接到 SoC 顶层
- `gpioB_i_ival` 现在被直接绑成 `32'b0`
- `gpioB_o_oval` 和 `gpioB_o_oe` 当前在 SoC 例化处是悬空的

这意味着：

- `UART0` 当前是有真实物理出口的
- `UART1` 虽然在 SoC 里映射到了 `gpioB[16:17]`，但板级顶层没有把它接出来

因此，板级顶层必须补一层串口复用逻辑。

### 2.4 当前物理管脚

在 `xdc/nexys_a7.xdc` 中，当前与串口相关的约束是：

- `gpioA[16]` -> `PACKAGE_PIN C4`
- `gpioA[17]` -> `PACKAGE_PIN D4`

RVFPGA 的 `rvfpganexys.xdc` 里给出了 Nexys A7 开关引脚，其中：

- `i_sw[0]` -> `PACKAGE_PIN J15`

因此本手册默认建议：

- 新增顶层输入 `uart_sel_sw`
- 把它绑到 `SW0 (J15)`

## 3. 本次改造的总体结构

建议先把整体结构想成下面这张图：

```text
E203 CPU
  -> UART1 ICB
  -> ICB/APB 接入点
  -> APB 到 WB8 桥
  -> RVFPGA uart_top (16550)
  -> uart1_txd / uart1_rxd
  -> gpioB[17] / gpioB[16]
  -> e203_top_nexys 中的串口 mux
  -> 板上物理 UART TX/RX
```

同时保留原 UART0：

```text
E203 CPU
  -> UART0 原 APB UART
  -> gpioA[17] / gpioA[16]
  -> e203_top_nexys 中的串口 mux
  -> 板上物理 UART TX/RX
```

最终效果是：

- SoC 内部同时保留 `UART0` 和 `UART1`
- 板子外部只有一组物理串口
- 通过 `uart_sel_sw` 决定当前这组物理串口接谁

## 4. 实施顺序总览

推荐严格按这个顺序做：

1. 先把 RVFPGA UART16550 所需源文件纳入工程
2. 新建一个 `APB -> WB8` 桥接模块
3. 修改 `e203_subsys_perips.v`，把 UART1 内核补成 `uart_top`
4. 修改 `e203_top_nexys.v`，做物理串口 `2 选 1`
5. 修改 `xdc/nexys_a7.xdc`，新增选择开关约束
6. 修改 `scripts/build_project.tcl`，把新增文件纳入脚本化构建
7. 进入 Vivado 跑综合、实现、下载
8. 分阶段验证：先 UART0，再 UART1，再开关切换

不要一上来同时改所有文件然后一次编译。最稳妥的方式是每一步都能单独解释、单独检查。

## 5. 模块 A：准备源文件和工程入口

### 5.1 需要带进来的 RVFPGA UART 文件

RVFPGA 的 UART16550 相关文件位于：

- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_top.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_wb.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_regs.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_transmitter.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_receiver.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_rfifo.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_tfifo.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_sync_flops.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/raminfr.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_defines.v`

最少要把上面这 10 个文件纳入工程。

### 5.2 `uart_defines.v` 的处理方式

`uart_top.v` 和相关子模块使用了：

```verilog
`include "uart_defines.v"
```

因此你必须保证 Vivado 能解析这个头文件。常见做法有两种：

做法 A：

- 把 `uart_defines.v` 加入工程
- 文件类型设为 `Verilog Header`
- 再把它设置成 `Global Include`

做法 B：

- 在 Vivado `Project Settings -> Verilog Include Paths` 中添加：
  - `RVFPGA/SweRVolfSoC/Peripherals/uart`

如果你只想先快速跑通，优先建议做法 B，因为最直观。

### 5.3 建议新增桥接文件位置

建议把你新写的桥接文件放在：

- `src/e203/perips/apb_uart/apb_uart1_apb2wb8.v`

这样位置最自然：

- 和当前 `apb_uart_sv` 同属 UART 外设目录
- 后续加到 Vivado 工程里也更清晰

### 5.4 Vivado 入口建议

你可以二选一：

方式 A：直接在 GUI 中维护

- 打开 `build/e203_nexys/e203_nexys.xpr`
- 手工 `Add Sources`
- 手工改 RTL

方式 B：同时维护脚本

- 修改 `scripts/build_project.tcl`
- 以后用脚本重建工程

如果你后面还会多次迭代，建议两者都维护，不要只改 GUI 工程。

## 6. 模块 B：新增 APB -> WB8 桥接模块

### 6.1 为什么桥接模块是必须的

当前 E203 的 UART1 入口经过 `sirv_gnrl_icb2apb` 后，拿到的是一组 32-bit APB 信号：

- `uart1_apb_paddr`
- `uart1_apb_pwdata`
- `uart1_apb_pwrite`
- `uart1_apb_pselx`
- `uart1_apb_penable`
- `uart1_apb_prdata`

而 RVFPGA 的 `uart_top` 是 8-bit Wishbone 接口，核心端口是：

- `wb_adr_i[2:0]`
- `wb_dat_i[7:0]`
- `wb_dat_o[7:0]`
- `wb_we_i`
- `wb_stb_i`
- `wb_cyc_i`
- `wb_ack_o`

所以不能直接把 APB 信号连过去，必须中间有一层协议和位宽转换。

### 6.2 这个桥需要做什么

建议新桥模块命名为：

- `apb_uart1_apb2wb8`

它的职责只有三件事：

1. 把 APB 地址转换成 16550 的 3-bit Wishbone 寄存器地址
2. 把 APB 的 32-bit 数据压成 Wishbone 的 8-bit 数据
3. 等待 `wb_ack_o`，再返回 APB 读数据和握手结果

### 6.3 地址映射怎么做

当前 E203 自带 `apb_uart_sv` 的寄存器地址就是按 `PADDR[4:2]` 取寄存器号。

因此为了让 UART1 这一块继续保持“32-bit APB、寄存器按 4 字节对齐”的访问习惯，建议桥里也这样做：

```text
wb_adr_i = PADDR[4:2]
```

这样软件侧寄存器间距就是：

- `0x00`
- `0x04`
- `0x08`
- ...

对应 16550 的 8 个寄存器槽位。

### 6.4 数据映射怎么做

建议桥接规则如下：

- 写数据：只取 `PWDATA[7:0]`，送给 `wb_dat_i`
- 读数据：把 `wb_dat_o[7:0]` 扩成 `{24'b0, wb_dat_o}`

这样最简单，也和当前 UART 类外设常见访问方式一致。

### 6.5 APB 握手建议

桥接模块建议使用一个简单状态机：

- `IDLE`
- `WB_REQ`
- `WB_WAIT_ACK`
- `APB_RSP`

推荐行为：

- 当 `PSEL & PENABLE` 有效时，启动一次 WB 访问
- 写访问：
  - `wb_we = 1`
  - `wb_cyc = 1`
  - `wb_stb = 1`
- 读访问：
  - `wb_we = 0`
  - `wb_cyc = 1`
  - `wb_stb = 1`
- 等 `wb_ack` 拉高后结束本次访问
- 把读回数据放入 `PRDATA`

建议桥对 APB 输出：

- `PREADY`：在收到 `wb_ack` 时拉高
- `PSLVERR`：默认 `1'b0`

### 6.6 推荐内部信号命名

建议在 `e203_subsys_perips.v` 里声明下面这组 UART1 Wishbone 线：

```text
wb_uart1_adr
wb_uart1_dat_i
wb_uart1_dat_o
wb_uart1_we
wb_uart1_cyc
wb_uart1_stb
wb_uart1_ack
wb_uart1_err
```

其中：

- `wb_uart1_err` 对 `uart_top` 来说其实不是必须的
- 如果你的桥内部想保留统一接口，可以声明它，但最终可以常量 `0`

### 6.7 一个很重要的实现备注

仓库里其实已经有一个现成模块：

- `src/e203/general/sirv_gnrl_icbs.v` 中的 `sirv_gnrl_icb32towishb8`

它可以做：

- `ICB -> 8-bit Wishbone`

这意味着后续你想优化时，可以考虑直接绕过 APB，用 ICB 直接进 Wishbone。

但本文主线不采用它，原因很简单：

- 你当前的 UART1 改造方案已经建立在现有 APB 接口上
- 先按 `APB -> WB8` 跑通最直接
- 等功能稳定后，再考虑把桥压缩成更短链路

## 7. 模块 C：修改 `e203_subsys_perips.v`

这一部分是核心 RTL 改动。

目标是：

- 保留 UART0、UART2 不动
- 保留 UART1 现有总线入口和 IOF 映射
- 把 UART1 的真实内核替换成 RVFPGA 的 `uart_top`

### 7.1 不要动的部分

下面这些保持不动：

- UART0 的 `sirv_gnrl_icb2apb + apb_uart_sv`
- UART2 的 `sirv_gnrl_icb2apb + apb_uart_sv`
- UART1 的 IOF 映射关系：
  - `gpioB[16]` -> UART1 RX
  - `gpioB[17]` -> UART1 TX

当前这个映射已经在文件尾部做好了，不需要重写。

### 7.2 要改的区域

要改的是 UART1 这一段，也就是：

- 已经有 `u_uart1_apb_icb2apb`
- 原本 `u_perips_apb_uart1` 被整段注释掉

你的目标是：

1. 保留 `u_uart1_apb_icb2apb`
2. 在它后面补上桥接模块
3. 再补上 `uart_top`

### 7.3 UART1 需要新增的线网

在 UART1 这一段新增：

```text
wire [2:0]  wb_uart1_adr;
wire [7:0]  wb_uart1_dat_i;
wire [7:0]  wb_uart1_dat_o;
wire        wb_uart1_we;
wire        wb_uart1_cyc;
wire        wb_uart1_stb;
wire        wb_uart1_ack;
wire        wb_uart1_err;
```

如果你桥里还想分读写完成，也可以加：

```text
wire        wb_uart1_ready;
```

但不是必须。

### 7.4 先例化 APB -> WB8 桥

桥接模块输入接 UART1 现有 APB 信号：

- `uart1_apb_paddr`
- `uart1_apb_pwdata`
- `uart1_apb_pwrite`
- `uart1_apb_pselx`
- `uart1_apb_penable`

桥接模块输出接：

- `uart1_apb_prdata`
- `wb_uart1_*`

推荐连接关系：

```text
clk      <- clk
rst_n    <- rst_n
PADDR    <- uart1_apb_paddr
PWDATA   <- uart1_apb_pwdata
PWRITE   <- uart1_apb_pwrite
PSEL     <- uart1_apb_pselx
PENABLE  <- uart1_apb_penable
PRDATA   -> uart1_apb_prdata
PREADY   -> 留空或接常量
PSLVERR  -> 留空或接常量
```

### 7.5 再例化 RVFPGA `uart_top`

`uart_top` 的推荐接法如下：

时钟和复位：

- `wb_clk_i` -> `clk`
- `wb_rst_i` -> `~rst_n`

Wishbone 接口：

- `wb_adr_i` -> `wb_uart1_adr`
- `wb_dat_i` -> `wb_uart1_dat_i`
- `wb_dat_o` -> `wb_uart1_dat_o`
- `wb_we_i`  -> `wb_uart1_we`
- `wb_stb_i` -> `wb_uart1_stb`
- `wb_cyc_i` -> `wb_uart1_cyc`
- `wb_ack_o` -> `wb_uart1_ack`
- `wb_sel_i` -> `4'b0001`

串口接口：

- `stx_pad_o` -> `uart1_txd`
- `srx_pad_i` -> `uart1_rxd`

中断：

- `int_o` -> `uart1_irq`

调制解调器相关未用接口：

- `rts_pad_o` -> 留空
- `dtr_pad_o` -> 留空
- `cts_pad_i` -> `1'b1`
- `dsr_pad_i` -> `1'b1`
- `ri_pad_i`  -> `1'b1`
- `dcd_pad_i` -> `1'b1`

说明：

- 这些调制解调器输入在 16550 语义里通常是低有效
- 先绑 `1'b1` 表示未使能、未激活，最安全

### 7.6 为什么这里不需要改 PLIC 主线

因为 `uart1_irq` 这条线在当前工程里已经存在，而且已经接入了更上层中断汇聚路径。

也就是说：

- 你只要在 `uart_top.int_o` 上驱动 `uart1_irq`
- 不需要再去改 `e203_subsys_main.v` 或 `PLIC` 总体连线

### 7.7 这一模块做完后的检查点

完成 `e203_subsys_perips.v` 修改后，先做一轮静态检查：

1. UART0 和 UART2 的实例有没有被误改。
2. UART1 是否只保留一条有效 TX 输出链路。
3. `uart1_irq` 是否只有一个驱动源。
4. `uart1_apb_prdata` 是否来自新的桥，而不是悬空。
5. `uart1_rxd` / `uart1_txd` 是否仍然通过原有 IOF 逻辑接到 `gpioB[16:17]`。

## 8. 模块 D：修改 `e203_top_nexys.v`

这一步负责把内部两个 UART 映射到同一组物理串口管脚。

### 8.1 顶层新增一个拨码开关输入

在 `e203_top_nexys` 端口列表中新增：

```verilog
input wire uart_sel_sw
```

建议定义语义为：

- `0`：物理串口连接 `UART0`
- `1`：物理串口连接 `UART1`

### 8.2 先把 GPIOB 从 SoC 顶层引出来

当前 `e203_soc_top dut(...)` 例化中：

- `io_pads_gpioB_o_oval()` 是悬空
- `io_pads_gpioB_o_oe()` 是悬空

先新增线网：

```text
wire [31:0] dut_io_pads_gpioB_o_oval;
wire [31:0] dut_io_pads_gpioB_o_oe;
reg  [31:0] dut_io_pads_gpioB_i_ival_mux;
```

然后把 SoC 例化改成：

- `.io_pads_gpioB_i_ival(dut_io_pads_gpioB_i_ival_mux)`
- `.io_pads_gpioB_o_oval(dut_io_pads_gpioB_o_oval)`
- `.io_pads_gpioB_o_oe(dut_io_pads_gpioB_o_oe)`

不要再直接把 `gpioB_i_ival` 绑死成 `32'b0`。

### 8.3 RX 方向怎么处理

目标是：

- 物理 RX 同时喂给 UART0 和 UART1

当前物理串口经过 `gpioA` 的 `IOBUF` 进入 SoC，所以你只需要：

1. 保持 `gpioA[16]` 原输入链路不变
2. 把这个物理 RX 同时镜像给 `gpioB[16]`

建议做法：

- 保留 `dut_io_pads_gpioA_i_ival[16]` 现有输入来源不变
- 新建 `dut_io_pads_gpioB_i_ival_mux`
- 默认全 0
- 单独把 bit16 赋值为物理 RX

推荐思路：

```text
gpioB_i_ival_mux = 32'b0
gpioB_i_ival_mux[16] = dut_io_pads_gpioA_i_ival[16]
```

这样：

- `UART0` 继续从 `gpioA[16]` 收数据
- `UART1` 通过 `gpioB_in_sync[16]` 收到同样的 RX 数据

### 8.4 TX 方向怎么处理

目标是：

- 物理 TX 只能有一个驱动源
- `UART0` 和 `UART1` 谁被选中，谁接到板上的物理 TX

因此在连接到 `gpioA[17]` 的 `IOBUF` 之前，必须插一个 mux。

建议新增两根最终送到物理 TX 的线：

```text
wire uart_phy_txd_oval;
wire uart_phy_txd_oe;
```

赋值规则：

```text
uart_sel_sw = 0:
  uart_phy_txd_oval = dut_io_pads_gpioA_o_oval[17]
  uart_phy_txd_oe   = dut_io_pads_gpioA_o_oe[17]

uart_sel_sw = 1:
  uart_phy_txd_oval = dut_io_pads_gpioB_o_oval[17]
  uart_phy_txd_oe   = dut_io_pads_gpioB_o_oe[17]
```

然后把 `gpioA[17]` 对应 `IOBUF` 的 `.I` 和 `.T` 改成使用这两根 mux 后的线。

### 8.5 一个常见误区

不要同时让下面两条路径都直接驱动物理 TX：

- `dut_io_pads_gpioA_o_oval[17]`
- `dut_io_pads_gpioB_o_oval[17]`

否则综合时很容易出现：

- `multiple drivers`
- `contention`

所以一定是：

- 先 mux
- 再进 `IOBUF`

### 8.6 顶层做完后的检查点

完成 `e203_top_nexys.v` 后，检查下面几点：

1. `gpioA[17]` 的物理 TX 只由一条 mux 后链路驱动。
2. `gpioB` 不再是完全悬空。
3. `gpioB_i_ival` 不再被整包绑成 `32'b0`。
4. `gpioB_i_ival[16]` 来自真实物理 RX 镜像。
5. `UART0` 的原始 RX/TX 路径没有被拆断。

## 9. 模块 E：修改 `xdc/nexys_a7.xdc`

### 9.1 串口引脚保持不动

当前物理串口相关约束保持不动：

- `gpioA[16]`
- `gpioA[17]`

因为你做的是内部复用，不是换物理口。

### 9.2 新增选择开关约束

建议新增：

```tcl
set_property -dict { PACKAGE_PIN J15 IOSTANDARD LVCMOS33 } [get_ports { uart_sel_sw }];
```

这里使用的是：

- `SW0`
- 引脚号来自 `RVFPGA/rvfpganexys.xdc`

如果你后面想换成别的开关，也可以替换为 RVFPGA 约束里其他 `i_sw[x]` 对应的管脚。

### 9.3 约束修改完成后的检查点

1. `uart_sel_sw` 在综合前不应再是 unconstrained port。
2. 串口物理管脚仍然只有 `gpioA[16]` 和 `gpioA[17]`。

## 10. 模块 F：修改工程源文件组织

这一部分分为 GUI 和 Tcl 两条线。

### 10.1 Vivado GUI 里要加哪些文件

在 `Add Sources` 里把下面文件加入 `Design Sources`：

- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_top.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_wb.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_regs.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_transmitter.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_receiver.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_rfifo.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_tfifo.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_sync_flops.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/raminfr.v`
- `RVFPGA/SweRVolfSoC/Peripherals/uart/uart_defines.v`
- `src/e203/perips/apb_uart/apb_uart1_apb2wb8.v`

### 10.2 `scripts/build_project.tcl` 要改哪些地方

如果你后面希望脚本重建工程时也能自动带上这些文件，那么至少要同步修改两处：

1. `checkRequiredFiles` 里的文件列表
2. `sources_1` 的 `files` 列表

建议把新增 UART 文件和桥接文件都加入这两处。

### 10.3 关于 include 的脚本处理

`build_project.tcl` 里当前没有现成的 `include_dirs` 设置。

因此脚本化方案里有两种选择：

方式 A：

- 把 `uart_defines.v` 当作普通工程源加入
- 再在 Vivado 工程里手工设置 `Global Include`

方式 B：

- 在 Tcl 里补 `include_dirs`
- 指向 `RVFPGA/SweRVolfSoC/Peripherals/uart`

如果你想少踩坑，建议最终把 `include_dirs` 也写进脚本，不要只依赖 GUI 状态。

## 11. 模块 G：Vivado 里的实际操作顺序

下面给一份可以直接照着点的顺序。

### 11.1 打开工程

方式 A：

- 打开 `build/e203_nexys/e203_nexys.xpr`

方式 B：

- 打开 Vivado Tcl Console
- `cd` 到工程根目录
- `source scripts/build_project.tcl`

### 11.2 添加源文件

如果走 GUI：

1. `Flow Navigator -> Add Sources`
2. 选择 `Add or create design sources`
3. 把 RVFPGA UART 相关文件和桥接文件加进去
4. 确认 `Top` 仍然是 `e203_top_nexys`
5. 设置 `uart_defines.v` 的 include 可见性

### 11.3 编辑 RTL

按顺序改：

1. `src/e203/subsys/e203_subsys_perips.v`
2. `src/e203_top_nexys.v`
3. `xdc/nexys_a7.xdc`
4. `scripts/build_project.tcl`

不建议先改约束再改 RTL，因为那样报错信息不直观。

### 11.4 跑综合和实现

建议顺序：

1. `Run Synthesis`
2. 修综合错误
3. `Run Implementation`
4. 修布局布线错误
5. `Generate Bitstream`

### 11.5 下载 bitstream

1. `Open Hardware Manager`
2. 连接板卡
3. 下载 bit

## 12. 模块 H：联调顺序

这一步建议按“先保命，再开新功能”的顺序。

### 12.1 第一阶段：只验证 UART0 没被破坏

把 `uart_sel_sw` 拨到 `0`：

- 期望现象：当前 UART0 行为和改造前一致

这一步没通过，不要继续调 UART1，说明你破坏了原链路。

### 12.2 第二阶段：验证 UART1 硬件通路

把 `uart_sel_sw` 拨到 `1`：

- 这时物理串口接到 UART1
- 但请注意：UART1 已经不是原来的 `apb_uart_sv`
- 它现在是 `16550` 寄存器模型

因此必须用“面向 16550 的软件”去访问 UART1 的地址空间，否则什么都不会出来。

### 12.3 很容易误判的一点

如果系统启动信息原本是从 UART0 打出来的，那么：

- 当 `uart_sel_sw = 1` 时，启动打印可能会消失

这不一定是硬件坏了，而是因为：

- 物理口已经切到 UART1
- 软件却还在往 UART0 打

所以 UART1 测试时建议两种方式之一：

方式 A：

- 先用 `uart_sel_sw = 0` 启动
- 程序跑起来后再切到 `1`
- 然后执行 UART1 的 16550 测试代码

方式 B：

- 直接编译一份“上电后就用 UART1 16550 发字符”的测试程序

### 12.4 第三阶段：验证切换逻辑

验证下面两档：

- `uart_sel_sw = 0`
  - UART0 正常
  - UART1 即便工作，也不应驱动物理 TX

- `uart_sel_sw = 1`
  - UART1 正常
  - UART0 不应再驱动物理 TX

## 13. 常见错误与排查

### 13.1 `multiple drivers` 出现在物理 TX

原因通常是：

- `gpioA[17]` 同时接了 UART0 和 UART1 的输出

解决：

- 必须在 `IOBUF` 之前先做 mux

### 13.2 找不到 `uart_defines.v`

原因通常是：

- 文件没加到工程
- 或者没有配置 include path/global include

解决：

- 把 `uart_defines.v` 加入工程
- 再设置 include path 或 `Global Include`

### 13.3 UART1 编译通过但没输出

优先排查：

1. `uart_sel_sw` 是否拨到 `1`
2. `gpioB_o_oval[17]` / `gpioB_o_oe[17]` 是否真的接入了 top mux
3. 软件是不是还在访问 UART0，而不是 UART1
4. 软件是不是按 16550 寄存器模型在写 UART1

### 13.4 UART1 能发不能收

优先排查：

1. `gpioB_i_ival[16]` 是否正确镜像了物理 RX
2. 顶层是否只镜像了 TX，没有镜像 RX
3. `uart1_rxd` 最终是否接到了 `gpioB_in_sync[16]`

### 13.5 中断不工作

优先排查：

1. `uart_top.int_o` 是否接到了 `uart1_irq`
2. 软件是否真的打开了 16550 对应的中断寄存器
3. PLIC 软件配置是否指向 UART1 这路中断源

## 14. 建议的实际落地顺序

如果你要真正开始写代码，推荐按下面这个最稳的顺序：

1. 先把 RVFPGA UART 相关源文件加入工程
2. 新建 `apb_uart1_apb2wb8.v`
3. 只在 `e203_subsys_perips.v` 里把 UART1 跑通到 `uart1_txd/u1_rxd`
4. 再改 `e203_top_nexys.v` 把 `gpioB` 引出来
5. 再加 `uart_sel_sw` 和 TX mux
6. 最后再补 `xdc` 和 `build_project.tcl`
7. 先验证 `uart_sel_sw=0` 下 UART0 正常
8. 再验证 `uart_sel_sw=1` 下 UART1 正常

## 15. 最后提醒

这次改造成功与否，关键不在“把 `uart_top` 例化出来”，而在下面三件事是否同时成立：

1. UART1 的总线访问真的能到 16550 核心
2. UART1 的 TX/RX 真的接到了 `gpioB[17:16]`
3. 板级顶层真的把 `gpioB` 和物理串口做了正确复用

只要这三件事分别验证通过，整个移植就基本稳了。

如果后续要继续细化，这份文档最适合继续补的内容有两项：

- `apb_uart1_apb2wb8.v` 的伪代码模板
- `e203_subsys_perips.v` 和 `e203_top_nexys.v` 的逐段端口映射模板

## 16. 两种方案对比

如果你现在要在两条路线里选一条，可以把本文和另一份直连文档配合看：

- 本文：`ICB -> APB -> APB2WB8 -> uart_top`
- 另一份：`ICB -> sirv_gnrl_icb32towishb8 -> uart_top`
  - 文档：`doc/RVFPGA_UART_ICB.md`

### 16.1 两条数据通路

方案 A：APB 桥接方案

```text
UART1 ICB
  -> sirv_gnrl_icb2apb
  -> uart1_apb2wb8
  -> uart_top
```

方案 B：直接 ICB 方案

```text
UART1 ICB
  -> sirv_gnrl_icb32towishb8
  -> uart_top
```

### 16.2 对比表

| 对比项 | 方案 A：APB -> WB8 | 方案 B：直接 `sirv_gnrl_icb32towishb8` |
| --- | --- | --- |
| 总线链路 | 更长：`ICB -> APB -> WB8` | 更短：`ICB -> WB8` |
| 新增自写 RTL | 需要自写 `uart1_apb2wb8` | 通常不需要新桥接文件 |
| 与当前 `perips` 风格一致性 | 更高，符合当前大量 `ICB -> APB` 的习惯 | 稍弱，UART1 变成特例 |
| `e203_subsys_perips.v` 改动 | 中等，主要是补 UART1 APB 后半段 | 中等偏大，需要把 UART1 从 APB 路径改成直连 ICB |
| 是否需要补 `cmd_size` | 不需要 | 需要把 UART1 的 `cmd_size` 从分发器接出来 |
| 软件访问方式 | 更接近当前 32-bit 外设使用习惯 | 更建议按 8-bit 方式访问 UART1 |
| 调试难度 | 更低，行为更接近原 APB UART | 稍高，地址和访问宽度更容易踩坑 |
| 逻辑复用程度 | 复用 `sirv_gnrl_icb2apb`，但要自写桥 | 直接复用仓库现成 `sirv_gnrl_icb32towishb8` |
| 首次 bring-up 风险 | 更低 | 稍高 |
| 后续结构简洁性 | 一般 | 更好 |

### 16.3 推荐结论

如果你的目标是：

- 先尽快把 UART1 跑通
- 先降低首版调试风险
- 让 UART1 接法尽量贴近当前 `perips` 风格

优先建议：

- 方案 A：APB -> WB8

如果你的目标是：

- 减少桥接层数
- 少写一层自定义桥接代码
- 后续愿意在软件侧配合 8-bit 访问 UART1

可以考虑：

- 方案 B：直接 `sirv_gnrl_icb32towishb8`
