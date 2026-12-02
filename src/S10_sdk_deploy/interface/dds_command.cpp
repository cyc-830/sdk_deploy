#include "s10_registration_extern.hpp"
#ifdef S10_SEPARATE_COMMAND_ENDPOINTS
#include "s10_command_binding_extern.hpp"
#endif
#include "s10_interfaces.h"
#include "dds_command_interface.hpp"

std::shared_ptr<interface::UserCommandInterface> interface::MakeDdsCommand(types::RobotName name) {
    return std::make_shared<DdsCommandInterface>(name);
}

void interface::AttachDdsCommandNode(const std::shared_ptr<UserCommandInterface>& command, const std::shared_ptr<rclcpp::Node>& node) {
    auto dds = std::dynamic_pointer_cast<DdsCommandInterface>(command);
    if (dds) dds->SetNode(node);
}
