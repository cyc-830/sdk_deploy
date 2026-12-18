#include "qw_connections.hpp"
#include "state_machine_base.h"
#include "hardware/s10_interface.hpp"
#include "dds_command_interface.hpp"

template void StateMachineBase::RunWithRobot(const std::shared_ptr<interface::RobotInterface>&);

namespace qw::detail {
void InitDdsCommand(types::RobotName name, std::shared_ptr<interface::UserCommandInterface>& command) {
    auto dds_ptr = std::make_shared<DdsCommandInterface>(name);
    command = dds_ptr;
}

void InitS10Hardware(std::shared_ptr<interface::RobotInterface>& robot) {
    robot = std::make_shared<S10Interface>("S10");
}

void AttachDdsNode(const std::shared_ptr<interface::UserCommandInterface>& command,
                   const std::shared_ptr<interface::RobotInterface>& robot) {
    auto dds_ptr = std::dynamic_pointer_cast<DdsCommandInterface>(command);
    if (dds_ptr) {
        dds_ptr->SetNode(robot->get_node());
    }
}
}  // namespace qw::detail
