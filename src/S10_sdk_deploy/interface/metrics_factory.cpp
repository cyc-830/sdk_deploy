#include "metrics_factory.hpp"

template rclcpp::PublisherFactory rclcpp::create_publisher_factory<
    s10_detail::MetricsMessage, std::allocator<void>, rclcpp::Publisher<s10_detail::MetricsMessage>>(
    const rclcpp::PublisherOptions&);
