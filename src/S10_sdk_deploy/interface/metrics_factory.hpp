#pragma once

#include <rclcpp/publisher_factory.hpp>
#include <statistics_msgs/msg/metrics_message.hpp>

// Node::create_subscription also compiles the optional topic statistics path.
// Only share the factory code, never the publishers or subscription options.
namespace s10_detail {
using MetricsMessage = statistics_msgs::msg::MetricsMessage;
}  // namespace s10_detail

extern template rclcpp::PublisherFactory rclcpp::create_publisher_factory<
    s10_detail::MetricsMessage, std::allocator<void>, rclcpp::Publisher<s10_detail::MetricsMessage>>(
    const rclcpp::PublisherOptions&);
