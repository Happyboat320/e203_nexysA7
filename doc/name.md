# E203 常见名字与整体代码层级

本文档仅保留两部分：

- 常见名字与全称
- 整个 `src/e203` 的代码层级

## 1. 常见名字与全称

| 名字 | 全称 | 中文含义 |
| --- | --- | --- |
| `soc` | System on Chip | 片上系统 |
| `subsys` | Subsystem | 子系统 |
| `top` | Top | 顶层 |
| `main` | Main | 主模块 |
| `core` | Core | 处理器核心 |
| `cpu` | Central Processing Unit | CPU |
| `ifu` | Instruction Fetch Unit | 取指单元 |
| `exu` | Execution Unit | 执行单元 |
| `lsu` | Load Store Unit | 访存单元 |
| `biu` | Bus Interface Unit | 总线接口单元 |
| `itcm` | Instruction Tightly Coupled Memory | 指令紧耦合存储器 |
| `dtcm` | Data Tightly Coupled Memory | 数据紧耦合存储器 |
| `mems` | Memories | 存储模块集合 |
| `mrom` | Mask ROM | 固化只读存储器 |
| `perip` | Peripheral | 外设 |
| `perips` | Peripherals | 外设集合 |
| `plic` | Platform-Level Interrupt Controller | 平台级中断控制器 |
| `clint` | Core-Local Interruptor | 核内本地中断控制器 |
| `hclkgen` | High-Speed Clock Generator | 高速时钟生成模块 |
| `pll` | Phase-Locked Loop | 锁相环 |
| `pllclkdiv` | PLL Clock Divider | PLL 时钟分频器 |
| `gfcm` | Glitch-Free Clock Mux | 无毛刺时钟复用器 |
| `rstsync` | Reset Synchronizer | 复位同步器 |
| `nice` | Nuclei Instruction Co-unit Extension | Nuclei 自定义指令扩展接口 |
| `debug` | Debug | 调试模块 |
| `dtm` | Debug Transport Module | 调试传输模块 |
| `csr` | Control and Status Register | 控制与状态寄存器 |
| `pmu` | Power Management Unit | 电源管理单元 |
| `aon` | Always-On | 常开电源域 |
| `fab` | Fabric | 片上互连/总线织构 |
| `gnrl` | General | 通用基础模块 |
| `sram` | Static Random Access Memory | 静态随机存储器 |
| `icb` | Internal Chip Bus | 片内总线 |
| `apb` | Advanced Peripheral Bus | APB 外设总线 |
| `axi` | Advanced eXtensible Interface | AXI 总线 |
| `ppi` | Private Peripheral Interface | 私有外设接口 |
| `sysper` | System Peripheral | 系统外设空间 |
| `sysmem` | System Memory | 系统存储空间 |
| `qspi` | Quad SPI | 四线 SPI |
| `gpio` | General Purpose Input/Output | 通用输入输出 |
| `uart` | Universal Asynchronous Receiver/Transmitter | 串口 |
| `spi` | Serial Peripheral Interface | 串行外设接口 |
| `i2c` | Inter-Integrated Circuit | I2C 总线 |
| `pwm` | Pulse Width Modulation | 脉宽调制 |
| `rtc` | Real-Time Clock | 实时时钟 |
| `wdog` | Watchdog | 看门狗 |
| `expl` | Example | 示例 |

## 2. `src/e203` 依赖层级

```text
推荐按下面这条“从底到顶”的主线来理解：

general
  ↓ 提供通用基础单元
fab
  ↓ 基于 general 搭建 ICB 互连
perips / mems / debug / core
  ↓ 基于 general、fab 形成可复用功能模块
subsys
  ↓ 把 core、perips、mems、debug 组装成 E203 子系统
soc
  ↓ 把 E203 子系统接到更外层 SoC
e203_soc_top

展开后可看成：

Level 0  基础层
├── general
│   ├── 通用寄存器、DFF、RAM、buffer、checker
│   └── 通用 ICB 组件：arbt / splt / buffer / icb2apb / icb2axi
└── 这一层基本不依赖上层，主要被后面所有层复用

Level 1  互连层
├── fab
│   ├── sirv_icb1to2_bus
│   ├── sirv_icb1to8_bus
│   └── sirv_icb1to16_bus
└── 依赖关系：fab 依赖 general

Level 2  功能实现层
├── perips
│   ├── GPIO / UART / SPI / I2C / PWM
│   ├── QSPI / AON / PMU / RTC / WDOG
│   └── PLIC / CLINT 的底层实现
├── mems
│   └── MROM
├── debug
│   └── Debug Module / JTAG DTM / Debug ROM / Debug RAM
├── core
│   ├── e203_cpu_top / e203_cpu / e203_core
│   ├── IFU / EXU / LSU / BIU
│   └── ITCM / DTCM / SRAM / 时钟复位等
└── 依赖关系：
    ├── core 主要依赖 general
    ├── perips 主要依赖 general + fab
    ├── mems 主要依赖 general + fab
    └── debug 主要依赖 general

Level 3  子系统组装层
├── e203_subsys_hclkgen
├── e203_subsys_plic
├── e203_subsys_clint
├── e203_subsys_perips
├── e203_subsys_mems
├── e203_subsys_nice_core
├── e203_subsys_main
└── e203_subsys_top
    依赖关系主线：
    e203_subsys_plic   ← perips + general
    e203_subsys_clint  ← perips + general
    e203_subsys_perips ← perips + fab + general
    e203_subsys_mems   ← mems + fab + general
    e203_subsys_main   ← hclkgen + cpu_top + plic + clint + perips + mems
    e203_subsys_top    ← subsys_main + debug

Level 4  SoC 顶层
├── soc
└── e203_soc_top
    依赖关系：e203_soc_top ← e203_subsys_top
```

## 4. 一句话记忆

```text
soc 负责最外层封装，subsys 负责系统拼装，core 负责 CPU 主体，
perips 负责外设，mems 负责存储，debug 负责调试，fab/general 提供总线与基础模块。
```
