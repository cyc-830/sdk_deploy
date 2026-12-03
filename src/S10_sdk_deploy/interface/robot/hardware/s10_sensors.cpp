#include "s10_shared_registration.hpp"
#include "s10_statistics_registration.inc"
#include "s10_sensor_subscriptions.h"

namespace interface {
rclcpp::Subscription<drdds::msg::ImuData>::SharedPtr SubscribeImu(
    rclcpp::Node& node, DdsInterface* receiver, void (DdsInterface::*callback)(drdds::msg::ImuData::SharedPtr)) {
    return s10_registration::Subscribe<drdds::msg::ImuData>(node, "/IMU_DATA", rclcpp::QoS(10).best_effort(),
        std::bind(callback, receiver, std::placeholders::_1));
}
rclcpp::Subscription<drdds::msg::BatteryData>::SharedPtr SubscribeBattery(
    rclcpp::Node& node, DdsInterface* receiver, void (DdsInterface::*callback)(drdds::msg::BatteryData::SharedPtr)) {
    return s10_registration::Subscribe<drdds::msg::BatteryData>(node, "/BATTERY_DATA", 10,
        std::bind(callback, receiver, std::placeholders::_1));
}
}
