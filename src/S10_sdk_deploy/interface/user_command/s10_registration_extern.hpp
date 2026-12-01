#pragma once
#include "s10_shared_registration.hpp"
namespace s10_registration {
extern template Statistics CreateStatistics<void>(rclcpp::Node&, Topics&, const rclcpp::SubscriptionOptions&);
extern template rclcpp::SubscriptionBase::SharedPtr Register<void>(
    rclcpp::Node&, Topics&, const std::string&, const rclcpp::QoS&,
    const rclcpp::SubscriptionOptions&, const rclcpp::SubscriptionFactory&);
}
