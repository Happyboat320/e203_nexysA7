# 使用 `sirv_gnrl_icb32towishb8` 直接接入 RVFPGA UART16550 的实施手册

本文档描述另一条实现路线：

- 不再走 `ICB -> APB -> 自写 APB2WB8`
- 而是直接走 `ICB -> sirv_gnrl_icb32towishb8 -> Wishbone8 -> uart_top`

这条路线适合你已经确认：

1. 想减少一层桥接逻辑
2. 想复用 E203 仓库已有的通用模块
3. 能接受 UART1 软件访问方式更偏向“8-bit 外设”的约束

## 1. 方案主线

这条方案的主数据通路是：

```text
E203 CPU
  -> UART1 ICB
  -> sirv_gnrl_icb32towishb8
  -> RVFPGA uart_top (16550)
  -> uart1_txd / uart1_rxd
  -> gpioB[17] / gpioB[16]
  -> e203_top_nexys 中的串口 mux
  -> 板上物理 UART TX/RX
```

和原先 `APB -> WB8` 方案相比，少了一层：

```text
sirv_gnrl_icb2apb
apb_uart1_apb2wb8
```

## 2. 为什么这个方案在当前工程里可行

### 2.1 UART1 当前已经有独立 ICB 分支

在 `src/e203/subsys/e203_subsys_perips.v` 里，UART1 当前是通过外设分发器的 `o6` 口分出去的，已经有完整的 ICB 信号：

- `uart1_apb_icb_cmd_valid`
- `uart1_apb_icb_cmd_ready`
- `uart1_apb_icb_cmd_addr`
- `uart1_apb_icb_cmd_read`
- `uart1_apb_icb_cmd_wdata`
- `uart1_apb_icb_cmd_wmask`
- `uart1_apb_icb_rsp_valid`
- `uart1_apb_icb_rsp_ready`
- `uart1_apb_icb_rsp_rdata`
- `uart1_apb_icb_rsp_err`

虽然名字里带着 `apb`，但本质上这组信号在 `u_uart1_apb_icb2apb` 之前，仍然是 ICB。

所以只要把这组 ICB 信号不再送到 `sirv_gnrl_icb2apb`，而是直接送到 `sirv_gnrl_icb32towishb8`，就能形成新的 UART1 链路。

### 2.2 工程里已经有现成 ICB -> Wishbone8 模块

仓库现成模块在：

- `src/e203/general/sirv_gnrl_icbs.v`

模块名：

- `sirv_gnrl_icb32towishb8`

它的职责正是：

- 把 32-bit ICB 事务转成 8-bit Wishbone 事务
- 带 ICB 响应缓冲
- 适合接 8-bit Wishbone 外设

这正好满足 UART16550 的 Wishbone8 接口需求。

## 3. 与 APB 方案相比，哪里会变

你需要把思路从下面这条：

```text
UART1 ICB
  -> sirv_gnrl_icb2apb
  -> APB 信号
  -> apb_uart1_apb2wb8
  -> Wishbone8
  -> uart_top
```

改成下面这条：

```text
UART1 ICB
  -> sirv_gnrl_icb32towishb8
  -> Wishbone8
  -> uart_top
```

因此变化点主要集中在 `e203_subsys_perips.v`：

1. UART1 这一路不再实例化 `u_uart1_apb_icb2apb`
2. 不再需要 `uart1_apb_paddr / uart1_apb_pwdata / uart1_apb_prdata`
3. 改为直接例化 `sirv_gnrl_icb32towishb8`
4. 再把其 Wishbone 输出接到 RVFPGA `uart_top`

## 4. 实施顺序

推荐按这个顺序做：

1. 准备 RVFPGA UART16550 源文件
2. 修改 `e203_subsys_perips.v`，把 UART1 改成直连 ICB -> Wishbone8
3. 修改 `e203_top_nexys.v`，保留与原文档相同的串口 mux 方案
4. 修改 `xdc/nexys_a7.xdc`，增加 `uart_sel_sw`
5. 修改 `scripts/build_project.tcl`
6. 先验证 UART0，再验证 UART1

## 5. 模块 A：源文件准备

这部分和原 `APB -> WB8` 文档基本一致。

### 5.1 必须加入的 RVFPGA UART 文件

仍然需要加入：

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

### 5.2 这条方案不再需要的文件

如果你走这条直连方案，那么自写桥接文件：

- `src/uart1_apb2wb8.v`

就不再是必须的。

如果这个文件已经在工程里加过，可以：

- 暂时保留，但不要实例化
- 或者直接从工程源里去掉

## 6. 模块 B：修改 `e203_subsys_perips.v`

这一部分是本方案的核心。

### 6.1 先补出 UART1 的 `cmd_size`

当前 UART1 这组 ICB 线只有：

- `valid/ready`
- `addr/read/wdata/wmask`
- `rsp`

但 `sirv_gnrl_icb32towishb8` 的输入端口里还有：

- `i_icb_cmd_size`

所以建议先新增：

```text
wire [1:0] uart1_apb_icb_cmd_size;
```

然后在 UART1 所属的外设分发 `o6` 口上，把原本空着的 `cmd_size` 接出来。

也就是把原先类似：

```text
.o6_icb_cmd_size ()
```

改成：

```text
.o6_icb_cmd_size (uart1_apb_icb_cmd_size)
```

说明：

- 这个模块当前内部对 `i_icb_cmd_size` 的使用并不重
- 但既然接口有这根线，建议仍然接出来，避免后面继续迭代时遗漏

### 6.2 删除或旁路 `u_uart1_apb_icb2apb`

当前 UART1 是：

```text
uart1_apb_icb_* -> sirv_gnrl_icb2apb -> uart1_apb_* -> UART 内核
```

这条方案里要改成：

```text
uart1_apb_icb_* -> sirv_gnrl_icb32towishb8 -> wb_uart1_* -> uart_top
```

所以：

- `u_uart1_apb_icb2apb` 这一整个实例不再需要
- `uart1_apb_paddr / uart1_apb_pwrite / uart1_apb_pselx / uart1_apb_penable / uart1_apb_pwdata / uart1_apb_prdata` 这一组 APB 中间线也不再需要

### 6.3 新增 UART1 的 Wishbone 线网

建议新增：

```text
wire [31:0] wb_uart1_adr_full;
wire [7:0]  wb_uart1_dat_i;
wire [7:0]  wb_uart1_dat_o;
wire        wb_uart1_we;
wire        wb_uart1_stb;
wire        wb_uart1_cyc;
wire        wb_uart1_ack;
```

如果你想表达得更清楚，也可以命名为：

```text
uart1_wb_adr_full
uart1_wb_dat_i
uart1_wb_dat_o
...
```

### 6.4 例化 `sirv_gnrl_icb32towishb8`

推荐连接关系如下：

ICB 侧：

- `i_icb_cmd_valid` -> `uart1_apb_icb_cmd_valid`
- `i_icb_cmd_ready` -> `uart1_apb_icb_cmd_ready`
- `i_icb_cmd_read`  -> `uart1_apb_icb_cmd_read`
- `i_icb_cmd_addr`  -> `uart1_apb_icb_cmd_addr`
- `i_icb_cmd_wdata` -> `uart1_apb_icb_cmd_wdata`
- `i_icb_cmd_wmask` -> `uart1_apb_icb_cmd_wmask`
- `i_icb_cmd_size`  -> `uart1_apb_icb_cmd_size`

ICB 响应侧：

- `i_icb_rsp_valid` -> `uart1_apb_icb_rsp_valid`
- `i_icb_rsp_ready` -> `uart1_apb_icb_rsp_ready`
- `i_icb_rsp_err`   -> `uart1_apb_icb_rsp_err`
- `i_icb_rsp_rdata` -> `uart1_apb_icb_rsp_rdata`

Wishbone 侧：

- `wb_adr`   -> `wb_uart1_adr_full`
- `wb_dat_w` -> `wb_uart1_dat_i`
- `wb_dat_r` <- `wb_uart1_dat_o`
- `wb_we`    -> `wb_uart1_we`
- `wb_stb`   -> `wb_uart1_stb`
- `wb_cyc`   -> `wb_uart1_cyc`
- `wb_ack`   <- `wb_uart1_ack`

时钟复位：

- `clk`   -> `clk`
- `rst_n` -> `bus_rst_n` 或 `rst_n`

这里建议优先用：

- `clk`
- `bus_rst_n`

理由是当前总线桥接类模块大都工作在 `clk + bus_rst_n` 这一组上，语义更一致。

### 6.5 如何把 Wishbone 地址接到 `uart_top`

这是本方案最容易搞混的地方。

#### 推荐接法

推荐：

```text
uart_top.wb_adr_i = wb_uart1_adr_full[4:2]
```

原因：

1. 当前 E203 外设普遍是 32-bit 总线、4 字节对齐寄存器风格
2. 这样 UART1 的寄存器偏移仍然可以保持：
   - `0x00`
   - `0x04`
   - `0x08`
   - ...
3. 和原来 `apb_uart_sv` 的寄存器访问习惯更接近

#### 另一种接法

如果你想完全按 8-bit UART16550 原生地址习惯来，也可以：

```text
uart_top.wb_adr_i = wb_uart1_adr_full[2:0]
```

但这意味着软件侧寄存器偏移会更偏向：

- `0x00`
- `0x01`
- `0x02`
- ...

这和当前 E203 外设常见的 `0x00/0x04/0x08` 风格不一致，不推荐作为第一版。

### 6.6 `uart_top` 的推荐接法

时钟复位：

- `wb_clk_i` -> `clk`
- `wb_rst_i` -> `~rst_n`

Wishbone 侧：

- `wb_adr_i` -> `wb_uart1_adr_full[4:2]`
- `wb_dat_i` -> `wb_uart1_dat_i`
- `wb_dat_o` -> `wb_uart1_dat_o`
- `wb_we_i`  -> `wb_uart1_we`
- `wb_stb_i` -> `wb_uart1_stb`
- `wb_cyc_i` -> `wb_uart1_cyc`
- `wb_ack_o` -> `wb_uart1_ack`
- `wb_sel_i` -> `4'b0001`

串口侧：

- `stx_pad_o` -> `uart1_txd`
- `srx_pad_i` -> `uart1_rxd`

中断：

- `int_o` -> `uart1_irq`

调制解调器未用端口：

- `rts_pad_o` -> 留空
- `dtr_pad_o` -> 留空
- `cts_pad_i` -> `1'b1`
- `dsr_pad_i` -> `1'b1`
- `ri_pad_i`  -> `1'b1`
- `dcd_pad_i` -> `1'b1`

## 7. 模块 C：软件访问约束

这条方案和 `APB -> WB8` 方案最大的差异，不在 RTL，而在“软件应该怎样访问 UART1”。

### 7.1 最重要的一条

`sirv_gnrl_icb32towishb8` 是面向 8-bit Wishbone 从设备的。

因此建议：

- UART1 软件访问使用字节读写
- 也就是 `lb/lbu/sb`
- 或者在 C 里用 `volatile uint8_t *`

不建议直接把 UART1 当成普通 32-bit 外设去做整字写入。

### 7.2 推荐的软件寄存器布局

如果你采用推荐接法：

```text
wb_adr_i = wb_uart1_adr_full[4:2]
```

那么推荐的软件寄存器偏移仍然写成：

```text
RBR/THR/DLL : 0x00
IER/DLM     : 0x04
IIR/FCR     : 0x08
LCR         : 0x0C
MCR         : 0x10
LSR         : 0x14
MSR         : 0x18
SCR         : 0x1C
```

但访问宽度应该是 8-bit。

也就是说，更像是：

```c
*(volatile uint8_t *)(UART1_BASE + 0x00) = value;
value = *(volatile uint8_t *)(UART1_BASE + 0x14);
```

而不是：

```c
*(volatile uint32_t *)(UART1_BASE + 0x00) = value;
```

### 7.3 这条约束为什么重要

如果你用整字写：

- `wmask` 可能变成 `4'b1111`
- `sirv_gnrl_icb32towishb8` 会按 one-hot byte lane 的逻辑取数据
- 写入结果就可能不符合预期

所以：

- 这条方案更适合“软件也愿意配合改成 8-bit 访问”的场景

## 8. 模块 D：`e203_top_nexys.v` 与 `xdc`

这部分和原文档完全一致，可以直接复用原 `APB -> WB8` 方案中的顶层和约束步骤：

- 在 `src/e203_top_nexys.v` 中新增 `uart_sel_sw`
- 让 `gpioB` 真正接到顶层线网
- 把物理 RX 镜像给 `gpioB[16]`
- 对物理 TX 做 `UART0/UART1` 二选一 mux
- 在 `xdc/nexys_a7.xdc` 中新增 `uart_sel_sw` 的开关约束

## 9. 模块 E：`build_project.tcl` 怎么改

这条方案里，脚本修改比 APB 桥方案更简单：

### 9.1 需要加入的文件

仍然加入 RVFPGA UART 相关文件。

### 9.2 不需要加入的文件

不需要把下面这个桥文件列入脚本：

- `src/uart1_apb2wb8.v`

### 9.3 仍然要做的 include 处理

仍然需要保证：

- `uart_defines.v`

能被 `uart_top.v`、`uart_wb.v`、`uart_regs.v` 等正确 include。

## 10. 联调顺序

推荐顺序：

1. 先确保 `uart_sel_sw = 0` 时 UART0 仍然正常
2. 再把 `uart_sel_sw = 1`
3. 用 8-bit 方式访问 UART1 寄存器
4. 先轮询收发，再测中断

不要一开始就同时验证：

- 开关切换
- 中断
- 启动日志
- 收发

这样排错会很慢。

## 11. 这条方案的优缺点

### 11.1 优点

- 少一层 `ICB -> APB -> 自写桥` 的中间逻辑
- 复用了 E203 仓库里已经存在的通用模块
- 新增自写 RTL 更少
- 总线链路更短，结构更“干净”

### 11.2 缺点

- 对软件访问方式要求更严格，推荐 byte access
- 与当前 `perips` 中大量 `ICB -> APB` 的风格不完全一致
- `uart1_apb_icb_*` 这组信号名会出现“名字带 apb、实际不走 apb”的语义别扭
- 首次接入时，地址映射和访问宽度更容易出错

## 12. 推荐使用场景

更推荐你在下面这些情况下选这条方案：

- 你希望长期保留这套 UART1 设计，而不是临时实验
- 你希望减少自写桥接代码
- 你愿意同步调整 UART1 软件驱动
- 你可以接受 UART1 与 UART0 的寄存器访问方式不完全一样

如果你的目标是“先最快跑起来”，那原文档里的 `APB -> WB8` 方案通常更稳。

## 13. 一句话结论

```text
APB 方案更像“顺着当前工程结构接进去”，
ICB 直连方案更像“从结构上做得更短更干净，但软件侧要更配合”。
```
