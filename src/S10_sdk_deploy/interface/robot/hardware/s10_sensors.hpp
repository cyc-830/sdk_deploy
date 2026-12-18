#pragma once

#include <rclcpp/node.hpp>
#include "drdds/msg/imu_data.hpp"
#include "drdds/msg/battery_data.hpp"

class DdsInterface;

namespace s10_detail {
// The subscription compiler only needs the callback types, not the robot's
// Eigen state. The original owner keeps both typed subscription handles.
struct SensorSubscriptions {
    rclcpp::Subscription<drdds::msg::ImuData>::SharedPtr& imu;
    rclcpp::Subscription<drdds::msg::BatteryData>::SharedPtr& battery;

    void start(const rclcpp::Node::SharedPtr& node, DdsInterface* receiver,
               void (DdsInterface::*on_imu)(drdds::msg::ImuData::SharedPtr),
               void (DdsInterface::*on_battery)(drdds::msg::BatteryData::SharedPtr));
};
}  // namespace s10_detail
