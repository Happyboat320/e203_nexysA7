# e203_NexysA7100T

基于开源 E203 RISC-V SoC 的 FPGA 工程，目标板卡为 Digilent Nexys A7-100T（XC7A100T）。

本仓库包含：
- E203 SoC RTL 源码及外设子模块
- 顶层封装与时钟分频逻辑
- Vivado 工程重建脚本（Tcl）
- 约束文件、仿真文件与示例程序内存镜像

## 项目内容

主要目标是将 E203 SoC 适配到 Nexys A7-100T 平台，形成可批量重建的 Vivado 工程。

关键点：
- 顶层设计：`src/e203_top_nexys.v`
- 时钟相关：`src/clkdivider.v` 与 `clk_wiz_0` IP
- 约束：`xdc/nexys_a7.xdc`
- 工程重建脚本：`scripts/build_project.tcl`

## 目录结构

```text
.
├── src/                # RTL 源码（E203 core/soc/subsys/perips + 顶层）
├── tb/                 # 仿真 testbench
├── xdc/                # 板级约束
├── scripts/            # Vivado Tcl 脚本（工程重建、IP 脚本）
├── ip/                 # 建议放置可复用的 IP 配置文件（如 clk_wiz_0.xci）
├── build/              # 本地构建输出目录（Vivado 工程/中间产物）
└── README.md
```

## 如何使用

### 1. 重建工程（推荐 batch）

在仓库根目录执行：

```bash
mkdir -p build
cd build
vivado -mode batch -source ../scripts/build_project.tcl -tclargs --origin_dir .. --project_name e203_nexys
```

执行完成后，Vivado 工程会在：

```text
build/e203_nexys/
```

### 2. GUI 打开与实现

```bash
cd build/e203_nexys
vivado e203_nexys.xpr
```

进入 GUI 后按需执行：
- Run Synthesis
- Run Implementation
- Generate Bitstream

## 维护建议

- 提交代码时，优先提交 `src/`、`xdc/`、`scripts/`、`ip/*.xci`
- `build/` 建议作为本地构建输出目录，不作为跨环境可重复输入
