# S10 四大核联合构建

从 SDK 根目录运行。此入口适用于原生 ARM64、ROS 2 Jazzy、CMake 3.28 及以上，进程必须可以使用 CPU 4、5、6、7。官方 colcon 和 ROSIDL 的 Python 运行依赖用于包发现、绑定生成与安装。

```bash
./tools/build-s10-workspace.sh --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
source build/s10-workspace/install/setup.bash
```

默认输出到仓库内的 `build/s10-workspace`。`--cmake-args` 后可传 CMake 配置选项，例如 `-DCMAKE_BUILD_TYPE=Release`、`-DCMAKE_EXPORT_COMPILE_COMMANDS=ON` 或 `-C <初始化缓存文件>`。联合入口固定构建 `s10_sdk_deploy` 及其依赖 `drdds`，使用 ARM 和 Ninja。指定自定义输出目录时，继续使用 `./tools/build-s10-workspace.sh OUTPUT [CMake 参数]`。

两包使用各自的 CMakeLists 和原优化配置。上层 CMake 在一张 Ninja 图中建立真实生产者与消费者边，colcon 调用两个真实安装脚本并生成各自的前缀。核 5 先编手柄库和策略发布工具，首次配置使用核 4、6、7。冷构建时，核 5 接着运行官方 colcon，准备包发现和安装入口。第一个包在复制文件前等待。随后四个大核以四作业编译，两包在编译成功后依次安装。如果编译失败，入口返回错误，可在同一输出目录修复后重试。可重复使用同一输出目录。普通 colcon 可直接在另一输出目录中使用。

实测配置使用加权 Ninja、十个原生生成器、LLD 和 GCC 编译期分配器。将工具预先放在仓库内或仓库旁的 `toolchain/` 目录，布局为 `bin/ninja`、`ld.lld`、`prefix/`（原生生成器）和 `libjemalloc.so.2`。也可用 `S10_WORKSPACE_TOOLCHAIN` 指定该目录。脚本识别工具后仍使用上面同一条命令，调用者可用 CMake 参数覆盖可选配置。已有 SDK 工具 `tools/prepare-s10-jazzy-c-generator.sh` 对应 Jazzy 的原生生成器准备步骤。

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

在原生 ARM64 Jazzy 环境中，从 SDK 根目录运行。将 Ninja 放入 `PATH`，并为全量构建使用空目录。

```bash
source /opt/ros/jazzy/setup.bash
CMAKE_GENERATOR=Ninja CMAKE_BUILD_PARALLEL_LEVEL=4 taskset -c 4,5,6,7 colcon build --packages-up-to s10_sdk_deploy --event-handlers desktop_notification- --cmake-args -DBUILD_PLATFORM=arm "-DCMAKE_PROJECT_INCLUDE=$PWD/cmake/s10-toolchain/S10ColconFast.cmake"
```

配置会启用找到的 LLD，并在有已准备好的 `toolchain/` 时启用原生 ROSIDL 生成器及 GCC 内存调优。colcon 依次构建并安装 `drdds` 和 `s10_sdk_deploy`，输出在常规的 `build/`、`install/` 和 `log/`。
