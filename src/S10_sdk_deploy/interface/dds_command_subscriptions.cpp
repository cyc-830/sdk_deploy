#include "s10_registration_extern.hpp"
#include "s10_command_binding_extern.hpp"

namespace interface {
template std::shared_ptr<rclcpp::Subscription<drdds::msg::Steer>> SubscribeCommand(
    rclcpp::Node&, const char*, DdsCommandInterface*, void (DdsCommandInterface::*)(drdds::msg::Steer::SharedPtr));
template std::shared_ptr<rclcpp::Subscription<std_msgs::msg::String>> SubscribeCommand(
    rclcpp::Node&, const char*, DdsCommandInterface*, void (DdsCommandInterface::*)(std_msgs::msg::String::SharedPtr));
}
