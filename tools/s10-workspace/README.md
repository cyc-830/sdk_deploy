# S10 四大核联合构建

从 SDK 根目录运行。此入口适用于原生 ARM64、ROS 2 Jazzy、CMake 3.28 及以上，进程必须可以使用 CPU 4、5、6、7。官方 colcon 和 ROSIDL 的 Python 运行依赖用于包发现、绑定生成与安装。

```bash
./tools/build-s10-workspace.sh --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
source build/s10-workspace/install/setup.bash
```

默认输出到仓库内的 `build/s10-workspace`。`--cmake-args` 后可传 CMake 配置选项，例如 `-DCMAKE_BUILD_TYPE=Release`、`-DCMAKE_EXPORT_COMPILE_COMMANDS=ON` 或 `-C <初始化缓存文件>`。联合入口固定构建 `s10_sdk_deploy` 及其依赖 `drdds`，使用 ARM 和 Ninja。指定自定义输出目录时，继续使用 `./tools/build-s10-workspace.sh OUTPUT [CMake 参数]`。

两包使用各自的 CMakeLists 和原优化配置。上层 CMake 在一张 Ninja 图中声明两包的依赖。首次构建时，一个大核先编手柄库和策略发布工具，再运行 colcon 准备安装。其余大核并行执行 CMake 配置。编译成功后，colcon 依次运行两包的安装脚本。可重复使用同一输出目录。

联合入口在编译开始前读取两次 `/proc/stat`，间隔 60 毫秒，采样等待最多 80 毫秒。一次采样用于本轮构建，超时使用固定的大核顺序。始终保持四个 Ninja 作业。若一个大核测得占用至少 40%，其余三个均低于 20%，优先把耗时最长的对象分给空闲核，忙核优先接短任务。较短的大对象若预计在忙核上比排队等待空闲核更早完成，也会派给忙核。

首次构建采用根据实测设置的默认耗时。每次编译成功后更新 `build/s10-task-times.tsv`，下一次联合构建读取同一份记录。C/C++ 对象优先记录编译进程及其子进程实际占用的 CPU 时间，生成和链接任务使用 Ninja 日志的耗时。可用 `S10_TASK_TIMES_FILE` 指定另一份记录。需要固定 CPU 顺序时，在命令前加 `S10_FIXED_CPU_ORDER=1`。

实测配置使用加权 Ninja、十个原生生成器、LLD 和 GCC 编译期分配器。默认入口会解包随库提供的工具。也可通过 `S10_WORKSPACE_TOOLCHAIN` 指定已有的 `toolchain/`，布局为 `bin/ninja`、`ld.lld`、`prefix/`（原生生成器）和 `libjemalloc.so.2`。调用者可用 CMake 参数覆盖可选配置。 [三种 ARM 编译入口](../../docs/s10-build-commands.md)

也可以分别指定工具位置，沿用原来的显式配置入口。

```bash
export S10_WORKSPACE_NINJA="$WEIGHTED_NINJA_BIN"
export S10_LLD_BIN_DIR="$LLVM_BIN"
export CXXFLAGS='--param=ggc-min-heapsize=1048576 --param=ggc-min-expand=150'
tools/build-s10-workspace.sh "$HOME/s10-workspace" \
  "-DCMAKE_PROJECT_INCLUDE=$PWD/cmake/s10-lld/S10ApplicationLink.cmake" \
  "-DDRDDS_NATIVE_GENERATOR_PREFIX=$ROSIDLCPP_PREFIX" -DDRDDS_NATIVE_C_TYPESOURCE=ON \
  -DDRDDS_USE_LLD=ON "-DS10_CC1PLUS_JEMALLOC=$JEMALLOC_LIBRARY"
```

标准 Ninja 也可执行同一构建图。复现实测的首次调度时，可在 Ninja 源码提交 `2777a9dfe96769fc7ef3884922f84ded6690ca29` 上应用本目录的 `ninja-cold-cost.patch`，用 CMake 从源码编译 Ninja，再将该可执行文件路径传给 `S10_WORKSPACE_NINJA`。首次调度按作业类别采用固定估值。在同一构建目录有实际日志后，该补丁优先采用实际时长。[Ninja 调度源码](https://github.com/ninja-build/ninja/blob/2777a9dfe96769fc7ef3884922f84ded6690ca29/src/build.cc)

## 标准 colcon 加速入口

在原生 ARM64 Jazzy 环境中，从 SDK 根目录运行。首次执行自动解包随库提供的标准 Ninja。全量计时使用新的检出目录。

```bash
source /opt/ros/jazzy/setup.bash
CMAKE_GENERATOR=Ninja CMAKE_BUILD_PARALLEL_LEVEL=4 taskset -c 4,5,6,7 colcon build --packages-up-to s10_sdk_deploy --event-handlers desktop_notification- --cmake-args -DBUILD_PLATFORM=arm "-DCMAKE_PROJECT_INCLUDE=$PWD/cmake/s10-toolchain/S10ColconFast.cmake"
```

配置启用 LLD、原生 ROSIDL 生成器及 GCC 内存调优。colcon 依次构建并安装 `drdds` 和 `s10_sdk_deploy`，输出在常规的 `build/`、`install/` 和 `log/`。
