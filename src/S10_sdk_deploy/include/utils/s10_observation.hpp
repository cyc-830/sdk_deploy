#pragma once

#include "basic_function.hpp"
#include <memory>

namespace interface {
class RobotInterface;

template<class Robot>
void ReadS10Observation(const std::shared_ptr<Robot>& robot, types::RobotBasicState& buffer) {
    buffer.base_rpy = robot->GetImuRpy();
    buffer.base_rot_mat = RpyToRm(buffer.base_rpy);
    buffer.base_omega = robot->GetImuOmega();
    buffer.base_acc = robot->GetImuAcc();
    buffer.joint_pos = robot->GetJointPosition();
    buffer.joint_vel = robot->GetJointVelocity();
    buffer.joint_tau = robot->GetJointTorque();
}
}
