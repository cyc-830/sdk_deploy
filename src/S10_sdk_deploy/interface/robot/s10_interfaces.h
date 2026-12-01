#pragma once

#include "custom_types.h"
#include <memory>
#include <string>

namespace rclcpp { class Node; }
namespace interface {
class RobotInterface;
class UserCommandInterface;
std::shared_ptr<RobotInterface> MakeS10Hardware(const std::string& name);
std::shared_ptr<UserCommandInterface> MakeDdsCommand(types::RobotName name);
void AttachDdsCommandNode(const std::shared_ptr<UserCommandInterface>& command, const std::shared_ptr<rclcpp::Node>& node);
void SpinRobotNode(const std::shared_ptr<rclcpp::Node>& node);
}
