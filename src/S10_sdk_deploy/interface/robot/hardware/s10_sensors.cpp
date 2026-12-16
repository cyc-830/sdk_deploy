#include "dds_interface.hpp"

void DdsInterface::SubscribeSensors() {
    imu_data_sub_ = node_->create_subscription<drdds::msg::ImuData>(
        "/IMU_DATA", rclcpp::QoS(10).best_effort(),
        std::bind(&DdsInterface::HandlerIMU, this, std::placeholders::_1));
    health_data_sub_ = node_->create_subscription<drdds::msg::BatteryData>(
        "/BATTERY_DATA", 10,
        std::bind(&DdsInterface::HandlerHealth, this, std::placeholders::_1));
}
