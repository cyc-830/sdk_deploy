# S10 SDK 三种 ARM 编译入口

同一份源码提供普通 colcon、联合 Ninja 和标准 colcon 加速三个入口。构建工具随库提供，首次编译时自动解包。仓库根目录的 `colcon_defaults.yaml` 关闭本工作区的桌面通知。 [colcon 官方配置说明](https://colcon.readthedocs.io/en/released/user/configuration.html#defaults-yaml)

环境为 ARM64 Ubuntu 24.04、ROS 2 Jazzy、GCC 13.3 和 CMake 3.28 及以上。板端应安装 colcon、`python3-colcon-defaults`、`libllvm18`、`libfmt9`、`jq` 和 Perl。随库的工具包提供标准 Ninja、加权 Ninja、LLD、rosidlcpp 0.5.0 和 jemalloc。SDK 的 CMake 在构建时调用原生 ROSIDL 生成器，基于当前消息定义生成并编译源码。各工具组件的许可文件在工具包的 `licenses/` 中。

## 编译指令

在 SDK 根目录执行。每种入口的全量计时均从新的检出目录开始。

### 普通 colcon

```bash
source /opt/ros/jazzy/setup.bash
taskset -c 4,5,6,7 colcon build --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
```

使用系统 GNU Make，由 colcon 选择四个并行任务。ARM Jazzy 的 `drdds` 使用原生 ROSIDL 生成器。在 CPU 4–7 为隔离大核的 RK3588 上，GNU Make 的生成文件时间戳更新由系统 `touch` 完成。产物位于仓库根目录的 `install/`。

在四个隔离大核上，Make 可以同时编译主程序、控制代码和手柄库。原生 Jazzy 构建检测到随库的 jemalloc、系统可用内存至少 6 GiB 且未指定其他编译器内存配置时，S10 会沿用联合构建的 GCC 内存参数。应用保持 `-O3`。如需使用系统默认分配器，在 `--cmake-args` 后加 `-DS10_CC1PLUS_JEMALLOC=`。

### 联合 Ninja

```bash
./tools/build-s10-workspace.sh --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
```

脚本加载 ROS 2 Jazzy，两包使用同一张 Ninja 构建图，使用原生 ROSIDL。产物位于 `build/s10-workspace/install/`。

默认 `--realtime` 按 CPU 负载实时分配编译任务。仅在停控的测试台上可选 `--preempt`，依次尝试 `SCHED_RR` 优先级 99、80、79、50。四档都不可用时按默认模式继续编译。调度选项放在 `--cmake-args` 之前。[调度模式与权限说明](../tools/s10-workspace/README.md#调度模式)

### 标准 colcon 加速

```bash
source /opt/ros/jazzy/setup.bash
CMAKE_GENERATOR=Ninja CMAKE_BUILD_PARALLEL_LEVEL=4 taskset -c 4,5,6,7 colcon build --packages-up-to s10_sdk_deploy --event-handlers desktop_notification- --cmake-args -DBUILD_PLATFORM=arm "-DCMAKE_PROJECT_INCLUDE=$PWD/cmake/s10-toolchain/S10ColconFast.cmake"
```

两包依次构建，使用原生 ROSIDL、Ninja 和 LLD。产物位于仓库根目录的 `install/`。

## 四大核分组复测

RK3588、ROS 2 Jazzy、GCC 13.3，固定 CPU 4–7 和四个作业，应用使用 `-O3`。下表为各入口一次独立全量的实际耗时，包含工具解包、配置、编译、链接和安装。测试关闭 ccache，保留系统页缓存。普通 Make 计时加上 `--event-handlers desktop_notification-`，排除桌面通知等待。

| 入口 | 上一轮 | 当前分组 |
|---|---:|---:|
| 普通 colcon + GNU Make | 36.972 秒 | 35.736 秒 |
| 标准 colcon + Ninja | 34.744 秒 | 34.256 秒 |
| 联合 Ninja，默认实时调度 | 30.354 秒 | 28.863 秒 |

控制组负责硬件和节点初始化，主程序无需包含具体 DDS 类。标准 Ninja 让主程序和三个控制对象同时开始编译。按联合构建实际参数统计，四个主要编译单元和独立增益对象的预处理非空行从 580708 降至 547728。旧分组耗时表会自动失效。

## 历史版本实测

106（RK3588）实测。三次构建开跑前 CPU 4–7 占用均为 0%，全量从空目录计至两个包安装完成，包含随库工具首次解包的时间。

| 编译入口 | 全量墙钟耗时 |
|---|---:|
| 普通 colcon + GNU Make | 35.874 秒 |
| 联合 Ninja | 26.948 秒 |
| 标准 colcon 加速 | 29.226 秒 |

三种入口的安装文件和符号链接清单一致，共 597 项。`rl_deploy` 均为 AArch64 可执行文件，`main.cpp` 使用 `-O3`。本轮验证覆盖构建及安装。

此前在 106 上用同一条普通 colcon 命令关闭通知测得官方原版 `aebe93a` 为 171.573 秒，发布源码 `776b200` 使用官方 ROSIDL 时为 47.328 秒。 [发布版优化记录](s10-optimization.md)

106 的系统临时目录空间较小。复测时可以将源码放在数据盘，并在执行命令前将 GCC 临时文件写到同一数据盘。

```bash
mkdir -p "$PWD/tmp"
export TMPDIR="$PWD/tmp"
export TMP="$TMPDIR" TEMP="$TMPDIR"
export CMAKE_C_COMPILER_LAUNCHER="/usr/bin/env;TMPDIR=$TMPDIR"
export CMAKE_CXX_COMPILER_LAUNCHER="$CMAKE_C_COMPILER_LAUNCHER"
```
