# S10 四大核联合构建

从 SDK 根目录运行。此入口适用于原生 ARM64、ROS 2 Jazzy、CMake 3.28 及以上，进程必须可以使用 CPU 4、5、6、7。官方 colcon 和 ROSIDL 的 Python 运行依赖用于包发现、绑定生成与安装。

```bash
./tools/build-s10-workspace.sh --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
source build/s10-workspace/install/setup.bash
```

默认输出到仓库内的 `build/s10-workspace`。`--cmake-args` 后可传 CMake 配置选项，例如 `-DCMAKE_BUILD_TYPE=Release`、`-DCMAKE_EXPORT_COMPILE_COMMANDS=ON` 或 `-C <初始化缓存文件>`。联合入口固定构建 `s10_sdk_deploy` 及其依赖 `drdds`，使用 ARM 和 Ninja。指定自定义输出目录时，继续使用 `./tools/build-s10-workspace.sh OUTPUT [CMake 参数]`。

两包使用各自的 CMakeLists 和原优化配置。上层 CMake 在一张 Ninja 图中声明两包的依赖。首次构建时，按采样得到的空闲比例降序排列四个大核。前三个核分别运行 CMake 配置、手柄库与策略发布工具的编译、colcon 安装准备。默认联合构建在 Jazzy ARM64 和 CMake 3.28 下，还会让第四个核提前查找 Python 开发依赖并用官方 ament 工具转换两份 `package.xml`。结果仅在本次配置中交给 CMake 核对。探测超时、环境不匹配或传入额外 CMake 选项时，沿用常规配置流程。随后 Ninja 用全部四个大核编译。编译成功后，colcon 依次运行两包的安装脚本。可重复使用同一输出目录。

### 联合构建的增量检查

保留构建目录，修改 `src/S10_sdk_deploy/run_policy/policy.gains` 后重跑同一条联合构建命令。默认入口会核对工作区、配置参数和环境摘要。匹配时交给 Ninja 检查 CMake 输入和源文件列表，继续构建并安装两包。安装准备可以并行，只有构建成功才会更新安装产物。新增或删除状态机源文件也会触发重新配置。

自定义输出目录、额外的 CMake 选项、替换 ROS 环境脚本或设置 `CMAKE_TOOLCHAIN_FILE` 时，脚本仍会显式配置。需要强制刷新默认配置时，可删除 `build/s10-workspace/build/.s10-configure`。首次构建不依赖此文件。

### 调度模式

默认的 `--realtime` 按运行中的 CPU 负载实时调整任务位置。编译器继承调用者的调度策略。普通用户从常规终端执行时使用 `SCHED_OTHER`。不加参数即为此模式。

只在停止运动控制的测试台上使用抢占模式。在 `--cmake-args` 之前加 `--preempt`。

```bash
./tools/build-s10-workspace.sh --preempt --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
```

使用 `--preempt` 时，脚本在构建前用 `chrt -r <优先级> /bin/true` 按 99、80、79、50 的顺序探测，选中第一个可用档位并打印结果。手柄和两包联合构建的 `cmake --build` 共用同一档。Ninja 和它启动的消息生成、编译、链接任务继承该优先级。配置、colcon 安装和最终运行的 SDK 不会被脚本提升优先级。

成功选档后保留初始负载采样、历史耗时和四核分配，关闭运行中换核。若没有 `chrt` 或四档均不可用，脚本不提升优先级，回到默认的动态调度模式继续构建。脚本不请求 sudo，不更改系统权限。选档只在构建前执行一次，编译错误会直接返回，不会换档重编。

切换模式可以复用原构建目录，已完成的对象不会因优先级变化而重新编译。对比全量耗时需要分别指定新的空输出目录。

实时调度可以让同核的后台任务长时间得不到 CPU，尤其在 `/proc/sys/kernel/sched_rt_runtime_us` 为 `-1` 时。请勿在运行控制、采集等有时限要求的任务时使用。[Linux 调度策略](https://man7.org/linux/man-pages/man7/sched.7.html) · [实时任务限流](https://docs.kernel.org/scheduler/sched-rt-group.html)

### 四个大核怎样分工

联合入口固定四个 Ninja 作业，编译仍在 CPU 4–7 上进行。启动时优先在小核上用 20 毫秒采样各大核可用时间，优先读取 `/proc/schedstat`，缺失时读取 `/proc/stat`。60 毫秒内未收到结果就沿用固定顺序。日志中的 `S10 dispatch time (us)` 记录负载采样与生成任务分配表的用时，二者之间的 CMake 配置单独计入整包时间。预计至少需要 5 个 CPU 秒的对象中，最长的四个按耗时从长到短，依次匹配可用时间从多到少的四个大核。忙核也参与编译，任务启动顺序仍受实际依赖约束。如果首选核正忙，启动器先尝试可用份额相差不超过 5 个百分点的空闲核。等候满 60 毫秒后，按空闲比例降序尝试其余核，以免编译任务相互阻塞。这个限制只控制启动时的选择，不会触发运行中换核。`S10 dispatch plan=… CPU=… wait_us=…` 记录计划编号、实际启动核和等待分配的微秒数。计时从启动器开始分配至拿到核，早于此时的 Ninja 依赖等待不计入。

默认耗时按 RK3588 上 GCC 13.3 的实测值标定。主程序、硬件控制合编组、命令订阅、传感器订阅分别按 20.80、21.15、18.75、20.10 个 CPU 秒估算。硬件控制组集中编译节点创建、执行器、硬件接线、控制参数和按键回调。主程序只使用硬件基类，独立使用时仍可直接包含原有的公开头文件。两个订阅单元直接调用 ROS 2 接口，不再重复解析 Eigen。消息包按生成后端区分编译成本。

在四大核默认合编配置下，Jazzy 的三个订阅编译单元共用一份统计消息发布器工厂的模板实例。它随传感器组编译，仍由各订阅通过 `Node::create_subscription` 创建自己的发布器。启用话题统计的方式和各话题的 QoS 均保持不变。关闭合编、切换其他 rclcpp 主版本或单独编译源码时，仍使用常规模板实例化。

两包安装成功后更新 `build/s10-task-times.tsv`，可用 `S10_TASK_TIMES_FILE` 指定路径。首行标记任务版本与编译配置。旧版无标记记录、编译器路径、构建类型、宏或编译选项不匹配时，自动使用默认估值。只清理 `build/s10-workspace` 会保留学习结果。需要固定 CPU 顺序时，在命令前加 `S10_FIXED_CPU_ORDER=1`。

| 任务 | 第二列（毫秒） | 第三列（毫秒） |
|---|---|---|
| 计划内的长编译任务 | 编译器及子进程的 CPU 时间 | GCC `-time` 记录的 `cc1plus` CPU 时间，已包含在第二列中 |
| 其他已计时的编译任务 | 编译器及子进程的 CPU 时间 | 无 |
| 生成和链接 | Ninja 记录的经过时间 | 无 |

小核上的监控进程默认每秒采样。用 GCC 前端预估时间减去该进程已获得的 CPU 时间，再计入驱动、汇编等收尾时间。将剩余 CPU 秒除以近期实际获得的 CPU 份额，得到预计剩余秒数。新样本占 70%，原估计占 30%。换核后重新测量该进程的份额。初始负载采样超时会按四核等权启动，运行中仍可调整。

两核可用份额至少相差 25 个百分点才考虑迁移。单向迁移和交换分别预留 0.05、0.10 秒的开销，扣除后预计最晚完成的长任务需同时提前至少 0.5 秒和 8%。前端估计剩余不足 0.5 个 CPU 秒的任务留在原核。迁往空闲核要求原任务连续两个周期获得的算力不超过单核的 75%。运行中互换要求连续两次选中同一对任务。调整后至少等 2 秒再评估。

在命令前加 `S10_MONITOR_HZ=0.5` 或 `S10_MONITOR_HZ=0.2` 可改为每 2 秒或 5 秒采样一次。`S10_MONITOR_HZ=0` 只做首次分配。启用监控时，输出目录的 `s10-balance.log` 记录每个长任务的已用 CPU 秒、前端剩余量、收尾估计、CPU 份额、预计剩余秒数及实际换核，预测值不能直接当作整包提速。

### 扩展 S10 应用

在 S10 包的 CMakeLists.txt 中，给现有程序添加 C 或 C++ 源文件可直接用 `target_sources(rl_deploy PRIVATE ...)`。单独派生硬件基类时链接 `s10_robot_interface`。在同一构建中新增使用具体硬件或命令类的可执行目标时，链接 `s10_control`，它包含已移到源文件的构造函数和订阅实现。

```cmake
add_executable(my_control my_control.cpp)
target_link_libraries(my_control PRIVATE s10_control)
```

状态机在 `qw_connections.cpp` 创建 `S10Interface` 和 `DdsCommandInterface`，并调用 `SetNode()` 共享节点。应用入口只编译状态控制和策略所需的类型。

二开仍可直接包含 `robot_interface.h`、`dds_command_interface.hpp`、`state_machine_base.h` 或 `quadruped_wheel/qw_state_machine.hpp`。这些公开头文件与 SDK 共用同一套类定义。直接使用 ROS 2 节点成员时，请显式包含 `<rclcpp/node.hpp>`，避免依赖其他头文件间接引入。

改 `run_policy/policy.gains` 后重新构建，`rl_deploy` 会更新增益并安装。独立包含策略头的程序使用上游默认增益，不自动读取该文件。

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

### Unix Makefiles

在原生 ARM64 Jazzy 环境中，若 CPU 4–7 是系统隔离核，且工作区已自动解包随库的构建工具，默认用 LLD 链接 `drdds` 的 11 个动态库和模块以及 `rl_deploy`。编译仍使用 GCC。下列命令在 SDK 根目录运行。

```bash
source /opt/ros/jazzy/setup.bash
export MAKEFLAGS=-j4 CMAKE_BUILD_PARALLEL_LEVEL=4 CCACHE_DISABLE=1
taskset -c 4,5,6,7 colcon build --packages-up-to s10_sdk_deploy --event-handlers desktop_notification- --cmake-args -DBUILD_PLATFORM=arm
```

要使用系统默认链接器，在最后追加 `-DS10_MAKE_LLD=OFF`。用 `-DS10_MAKE_LLD=ON` 可重新启用。若已有工程显式指定了 `DRDDS_USE_LLD`、工具链或链接选项，请检查原有 CMake 缓存。比较两种生成器时各用独立的空构建目录。

### Ninja

在原生 ARM64 Jazzy 环境中，从 SDK 根目录运行。首次执行自动解包随库提供的标准 Ninja。全量计时使用新的检出目录。

```bash
source /opt/ros/jazzy/setup.bash
CMAKE_GENERATOR=Ninja CMAKE_BUILD_PARALLEL_LEVEL=4 taskset -c 4,5,6,7 colcon build --packages-up-to s10_sdk_deploy --event-handlers desktop_notification- --cmake-args -DBUILD_PLATFORM=arm "-DCMAKE_PROJECT_INCLUDE=$PWD/cmake/s10-toolchain/S10ColconFast.cmake"
```

配置启用 LLD、原生 ROSIDL 生成器及 GCC 内存调优。colcon 依次构建并安装 `drdds` 和 `s10_sdk_deploy`，输出在常规的 `build/`、`install/` 和 `log/`。
