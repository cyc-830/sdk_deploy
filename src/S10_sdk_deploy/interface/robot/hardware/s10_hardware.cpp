#include "s10_registration_extern.hpp"
#include "s10_sensor_subscriptions.h"
#include "s10_interfaces.h"
#include "s10_interface.hpp"
#include "s10_observation.hpp"

interface::RobotInterface::RobotInterface(const std::string& robot_name, int dof_num)
    : robot_name_(robot_name), dof_num_(dof_num) {
    start_flag_ = true;
    joint_cmd_ = Eigen::Matrix<float, Eigen::Dynamic, 5>::Zero(dof_num_, 5);
    node_ = std::make_shared<rclcpp::Node>("rl_deploy");
}

std::shared_ptr<interface::RobotInterface> interface::MakeS10Hardware(const std::string& name) {
    return std::make_shared<S10Interface>(name);
}

void interface::SpinRobotNode(const std::shared_ptr<rclcpp::Node>& node) {
    rclcpp::spin(node);
}

void DdsInterface::SubscribeSensors() {
    imu_data_sub_ = interface::SubscribeImu(*node_, this, &DdsInterface::HandlerIMU);
    health_data_sub_ = interface::SubscribeBattery(*node_, this, &DdsInterface::HandlerHealth);
}

template void interface::ReadS10Observation<interface::RobotInterface>(
    const std::shared_ptr<interface::RobotInterface>&, types::RobotBasicState&);
