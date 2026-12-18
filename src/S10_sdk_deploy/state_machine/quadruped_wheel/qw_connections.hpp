#pragma once

#include "command_types.h"
#include <memory>

namespace interface {
class RobotInterface;
class UserCommandInterface;
}

// Keep concrete DDS classes out of the state and policy translation unit.
namespace qw::detail {
void InitDdsCommand(types::RobotName name, std::shared_ptr<interface::UserCommandInterface>& command);
void InitS10Hardware(std::shared_ptr<interface::RobotInterface>& robot);
void AttachDdsNode(const std::shared_ptr<interface::UserCommandInterface>& command,
                   const std::shared_ptr<interface::RobotInterface>& robot);
}  // namespace qw::detail
