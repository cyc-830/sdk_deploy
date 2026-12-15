# 山猫 S10 SDK · RK3588 独立工程

从公开发布版 `51f8c84` 整理。工作区包含两个 ROS 2 包，分别是策略部署 `s10_sdk_deploy` 和它依赖的消息包 `drdds`。[发布源码](https://github.com/cyc-830/sdk_deploy/tree/51f8c8487d3f3ddb14c24f9aee1fff1d4c038b85)

- `src/S10_sdk_deploy` 包含策略模型、手柄实现及 SDK 随附的第三方依赖。
- `src/drdds` 包含 20 条消息、1 个服务及完整 C、C++、Python 绑定的生成规则。
- `tools/` 和 `cmake/` 提供构建入口及随附的 ARM64 工具。联合入口会在首次构建时解包工具。

## 在 RK3588 上编译

环境为 ARM64 Ubuntu 24.04、ROS 2 Jazzy、GCC/G++ 13.3、CMake 3.28 或兼容版本。板端需具备 ament、ROSIDL、colcon、`python3-colcon-defaults`、`libllvm18`、`libfmt9`、`jq` 和 Perl。联合入口固定使用 CPU 4–7。

从本工程根目录运行：

```bash
./tools/build-s10-workspace.sh --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
```

产物位于 `build/s10-workspace/install/`。运行时保留同一份源码目录，供程序查找 ONNX 运行库和模型。

```bash
source /opt/ros/jazzy/setup.bash
source build/s10-workspace/install/setup.bash
ros2 pkg executables s10_sdk_deploy
```

[三种编译入口](docs/s10-build-commands.md) · [SDK 使用说明](src/S10_sdk_deploy/README.md) · [许可证](LICENSE)
