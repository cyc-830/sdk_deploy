#include "s10_sensors.hpp"

#include <functional>

void s10_detail::SensorSubscriptions::start(
    const rclcpp::Node::SharedPtr& node, DdsInterface* receiver,
    void (DdsInterface::*on_imu)(drdds::msg::ImuData::SharedPtr),
    void (DdsInterface::*on_battery)(drdds::msg::BatteryData::SharedPtr)) {
    imu = node->create_subscription<drdds::msg::ImuData>(
        "/IMU_DATA", rclcpp::QoS(10).best_effort(),
        std::bind(on_imu, receiver, std::placeholders::_1));
    battery = node->create_subscription<drdds::msg::BatteryData>(
        "/BATTERY_DATA", 10,
        std::bind(on_battery, receiver, std::placeholders::_1));
}
