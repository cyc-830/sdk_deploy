#include "dds_command_interface.hpp"
#include "motion_state_feedback.hpp"

void DdsCommandInterface::KeyCallback(const std_msgs::msg::String::SharedPtr msg) {
    std::lock_guard<std::mutex> lock(cmd_mutex_);
    const std::string& keyStr = msg->data;
    std::cout << "[DDS] Key: " << keyStr << std::endl;

    if (keyMap.count(keyStr)) {
        KeyCode code = keyMap[keyStr];
        switch (code) {
            case KeyCode::L1:
                if (msfb_->GetCurrentState() == RobotMotionState::WaitingForStand
                    || msfb_->GetCurrentState() == RobotMotionState::LieDown) {
                    usr_cmd_->target_mode = uint8_t(RobotMotionState::StandingUp);
                    std::cout << "[DDS][MODE] Standing Up" << std::endl;
                }
                break;
            case KeyCode::L2:
                if (msfb_->GetCurrentState() == RobotMotionState::StandingUp) {
                    usr_cmd_->target_mode = uint8_t(RobotMotionState::RLControlMode);
                    std::cout << "[DDS][MODE] RL Control" << std::endl;
                }
                break;
            case KeyCode::R1:
                if (msfb_->GetCurrentState() == RobotMotionState::StandingUp
                    || msfb_->GetCurrentState() == RobotMotionState::RLControlMode) {
                    usr_cmd_->target_mode = uint8_t(RobotMotionState::LieDown);
                    std::cout << "[DDS][MODE] Lie Down" << std::endl;
                }
                break;
            case KeyCode::R2:
                usr_cmd_->target_mode = uint8_t(RobotMotionState::JointDamping);
                std::cout << "[DDS][MODE] Joint Damping" << std::endl;
                break;
            default:
                break;
        }
    }
}
