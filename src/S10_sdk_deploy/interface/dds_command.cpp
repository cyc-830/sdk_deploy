#include "dds_command_interface.hpp"

void DdsCommandInterface::Start() {
    if (!node_) {
        std::cerr << "[DDS] Error: node not set! Call SetNode() first." << std::endl;
        return;
    }

    // 订阅 /STEER 话题（轴指令），参考 basic_server 发出端
    steer_sub_ = node_->create_subscription<drdds::msg::Steer>(
        "/STEER", 10,
        std::bind(&DdsCommandInterface::SteerCallback, this, std::placeholders::_1));

    // 订阅 /GAMEPAD_KEY 话题（按键），参考 basic_server 发出端
    key_sub_ = node_->create_subscription<std_msgs::msg::String>(
        "/GAMEPAD_KEY", 10,
        std::bind(&DdsCommandInterface::KeyCallback, this, std::placeholders::_1));

    std::cout << "\n╔════════════════════════════════════════════════╗\n"
              << "║              DDS COMMAND INTERFACE              ║\n"
              << "╚════════════════════════════════════════════════╝\n"
              << "  Topics:\n"
              << "    /STEER      → x=Forward, y=Side, yaw=Yaw\n"
              << "    /GAMEPAD_KEY → key name string\n"
              << "  Keys: L1=Stand  L2=RL Ctrl  R1=Lie Down  R2=Damping\n"
              << "\n";
}
