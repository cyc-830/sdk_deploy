#pragma once

#include "robot_interface_base.h"
#include <rclcpp/node.hpp>

// Only constructors of derived robots need the complete ROS node definition.
namespace interface {
inline RobotInterface::RobotInterface(const std::string& robot_name, int dof_num)
    : robot_name_(robot_name), dof_num_(dof_num) {
    start_flag_ = true;
    joint_cmd_ = Eigen::Matrix<float, Eigen::Dynamic, 5>::Zero(dof_num_, 5);
    node_ = std::make_shared<rclcpp::Node>("rl_deploy");
}
}  // namespace interface
