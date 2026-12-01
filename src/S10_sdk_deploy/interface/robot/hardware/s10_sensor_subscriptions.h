#pragma once

#include <drdds/msg/imu_data.hpp>
#include <drdds/msg/battery_data.hpp>
#include <rclcpp/node.hpp>

class DdsInterface;

namespace interface {
rclcpp::Subscription<drdds::msg::ImuData>::SharedPtr SubscribeImu(
    rclcpp::Node& node, DdsInterface* receiver, void (DdsInterface::*callback)(drdds::msg::ImuData::SharedPtr));
rclcpp::Subscription<drdds::msg::BatteryData>::SharedPtr SubscribeBattery(
    rclcpp::Node& node, DdsInterface* receiver, void (DdsInterface::*callback)(drdds::msg::BatteryData::SharedPtr));
}
