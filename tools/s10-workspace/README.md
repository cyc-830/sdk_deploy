# S10 四大核联合构建

从 SDK 根目录运行。此入口适用于原生 ARM64、ROS 2 Jazzy、CMake 3.28 及以上，进程必须可以使用 CPU 4、5、6、7。官方 colcon 和 ROSIDL 的 Python 运行依赖用于包发现、绑定生成与安装。

```bash
./tools/build-s10-workspace.sh --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
source build/s10-workspace/install/setup.bash
```

默认输出到仓库内的 `build/s10-workspace`。`--cmake-args` 后可传 CMake 配置选项，例如 `-DCMAKE_BUILD_TYPE=Release`、`-DCMAKE_EXPORT_COMPILE_COMMANDS=ON` 或 `-C <初始化缓存文件>`。联合入口固定构建 `s10_sdk_deploy` 及其依赖 `drdds`，使用 ARM 和 Ninja。指定自定义输出目录时，继续使用 `./tools/build-s10-workspace.sh OUTPUT [CMake 参数]`。

两包使用各自的 CMakeLists 和原优化配置。上层 CMake 在一张 Ninja 图中声明两包的依赖。首次构建时，一个大核先编手柄库和策略发布工具，再运行 colcon 准备安装。其余大核并行执行 CMake 配置。编译成功后，colcon 依次运行两包的安装脚本。可重复使用同一输出目录。

### 调度模式

默认的 `--realtime` 按运行中的 CPU 负载实时调整任务位置。编译器继承调用者的调度策略。普通用户从常规终端执行时使用 `SCHED_OTHER`。不加参数即为此模式。

只在停止运动控制的测试台上使用抢占模式。在 `--cmake-args` 之前加 `--preempt`。

```bash
./tools/build-s10-workspace.sh --preempt --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
```

`--preempt` 保留初始负载采样、历史耗时和四核分配，关闭运行中换核。脚本用 `chrt -r 99` 执行手柄和两包联合构建的 `cmake --build`。Ninja 及其启动的消息生成、编译、链接任务都使用 `SCHED_RR` 优先级 99。这样即使大核忙于编译，Ninja 仍能及时派发后续任务。配置、colcon 安装和最终运行的 SDK 不会被脚本提升优先级。

切换模式可以复用原构建目录，已完成的对象不会因优先级变化而重新编译。对比全量耗时需要分别指定新的空输出目录。

脚本先用当前账号执行 `chrt -r 99 /bin/true`。该检查失败时直接退出，脚本不请求 sudo，不给文件设置权限。若普通用户无法使用实时优先级 99，请继续使用默认模式，或让设备管理员评估该账号的实时权限。

实时优先级 99 可以让同核的后台任务长时间得不到 CPU，尤其在 `/proc/sys/kernel/sched_rt_runtime_us` 为 `-1` 时。请勿在运行控制、采集等有时限要求的任务时使用。[Linux 调度策略](https://man7.org/linux/man-pages/man7/sched.7.html) · [实时任务限流](https://docs.kernel.org/scheduler/sched-rt-group.html)

### 四个大核怎样分工

联合入口固定四个 Ninja 作业，编译仍在 CPU 4–7 上进行。启动时用 40 毫秒采样各核可用时间，优先读取 `/proc/schedstat`，缺失时读取 `/proc/stat`。70 毫秒内未收到结果就沿用固定顺序。预计至少需要 5 个 CPU 秒的对象中，最长的四个按耗时从长到短，依次匹配可用时间从多到少的四个大核。忙核也参与编译，任务启动顺序仍受实际依赖约束。

首次构建采用根据实测设置的默认耗时。每次编译成功后更新 `build/s10-task-times.tsv`，下一次联合构建读取同一份记录。C/C++ 对象优先记录编译进程及其子进程实际占用的 CPU 时间，生成和链接任务使用 Ninja 日志的耗时。可用 `S10_TASK_TIMES_FILE` 指定另一份记录。需要固定 CPU 顺序时，在命令前加 `S10_FIXED_CPU_ORDER=1`。

小核上的监控进程默认每秒读取一次长任务的 GCC 前端进度。用剩余 CPU 秒除以最近实际获得的 CPU 份额，估算各任务还要运行多久。仅当两个核的可用份额相差至少 25 个百分点，且预计最晚完成的长任务能提前至少 0.5 秒和 8% 时，才考虑迁移。迁往空闲核要求原任务连续两个周期获得的算力不超过单核的 75%。运行中互换要求连续两次选中同一对任务。调整后至少等 2 秒再评估。

在命令前加 `S10_MONITOR_HZ=0.5` 或 `S10_MONITOR_HZ=0.2` 可改为每 2 秒或 5 秒采样一次。`S10_MONITOR_HZ=0` 只做首次分配。启用监控时，输出目录的 `s10-balance.log` 记录实际换核和预测的剩余时间，预测值不能直接当作整包提速。

### 工具配置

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
