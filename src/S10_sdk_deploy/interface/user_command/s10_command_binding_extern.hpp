#pragma once

#include "s10_command_binding.hpp"
#include <drdds/msg/steer.hpp>
#include <std_msgs/msg/string.hpp>

class DdsCommandInterface;

namespace interface {
extern template std::shared_ptr<rclcpp::Subscription<drdds::msg::Steer>> SubscribeCommand(
    rclcpp::Node&, const char*, DdsCommandInterface*, void (DdsCommandInterface::*)(drdds::msg::Steer::SharedPtr));
extern template std::shared_ptr<rclcpp::Subscription<std_msgs::msg::String>> SubscribeCommand(
    rclcpp::Node&, const char*, DdsCommandInterface*, void (DdsCommandInterface::*)(std_msgs::msg::String::SharedPtr));
}
