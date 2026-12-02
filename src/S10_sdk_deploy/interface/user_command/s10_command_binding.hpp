#pragma once

#include "s10_shared_registration.hpp"
#include <functional>

namespace interface {
template<class Message, class Receiver>
std::shared_ptr<rclcpp::Subscription<Message>> SubscribeCommand(
    rclcpp::Node& node, const char* topic, Receiver* receiver,
    void (Receiver::*callback)(std::shared_ptr<Message>)) {
    return s10_registration::Subscribe<Message>(node, topic, 10,
        std::bind(callback, receiver, std::placeholders::_1));
}
}
