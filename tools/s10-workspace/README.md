# S10 四大核联合构建

从 SDK 根目录运行。此入口适用于原生 ARM64、ROS 2 Jazzy、CMake 3.28 及以上，进程必须可以使用 CPU 4、5、6、7。官方 colcon 和 ROSIDL 的 Python 运行依赖用于包发现、绑定生成与安装。

```bash
./tools/build-s10-workspace.sh --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
source build/s10-workspace/install/setup.bash
```

默认输出到仓库内的 `build/s10-workspace`。`--cmake-args` 后可传 CMake 配置选项，例如 `-DCMAKE_BUILD_TYPE=Release`、`-DCMAKE_EXPORT_COMPILE_COMMANDS=ON` 或 `-C <初始化缓存文件>`。联合入口固定构建 `s10_sdk_deploy` 及其依赖 `drdds`，使用 ARM 和 Ninja。指定自定义输出目录时，继续使用 `./tools/build-s10-workspace.sh OUTPUT [CMake 参数]`。

两包使用各自的 CMakeLists 和原优化配置。上层 CMake 在一张 Ninja 图中声明两包的依赖。首次构建时，一个大核先编手柄库和策略发布工具，再运行 colcon 准备安装。其余大核并行执行 CMake 配置。编译成功后，colcon 依次运行两包的安装脚本。可重复使用同一输出目录。

联合入口在全量构建启动时采样 CPU 4–7 的占用率，优先使用空闲大核。如果一个大核占用至少 45%，其余三个均低于 15%，正式编译采用三路并行，避免大对象被拖在忙核上。其余情况采用四路并行。每次全量构建开始时选择一次。需要用原来的固定分配和四路并行复测时，在命令前加 `S10_FIXED_CPU_ORDER=1`。增量构建采用固定分配。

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
