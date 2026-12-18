#pragma once

#include "robot_interface.h"
#include "state_machine_core.h"
#include <rclcpp/executors.hpp>

// This public header also works for a standalone StateMachineBase subclass.
// rl_deploy instantiates the same member in the hardware translation unit.
template<class Robot>
void StateMachineBase::RunWithRobot(const std::shared_ptr<Robot>& robot) {
    run_thread_ = std::thread(&StateMachineBase::RunThread, this);
    rclcpp::spin(robot->get_node());

    if (run_thread_.joinable())
        run_thread_.join();
}
