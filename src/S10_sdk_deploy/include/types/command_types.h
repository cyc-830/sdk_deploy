#pragma once

#include <stdint.h>

namespace types {
enum RobotName{
    S10 = 11,
};

enum RobotType{
    QuadrupedWheel = 1,
};

enum RobotMotionState{
    WaitingForStand = 0,
    StandingUp      = 1,
    JointDamping    = 2,
    LieDown         = 4,
    RLControlMode   = 6,
};

enum StateName{
    kInvalid      = -1,
    kIdle         = 0,
    kStandUp      = 1,
    kJointDamping = 2,
    kLieDown      = 4,
    kRLControl    = 6,
};

enum RemoteCommandType{
    kKeyBoard = 0,
    kGamepad,
    kDDS,
};

enum KeyCode {
    L1,
    L2,
    R1,
    R2,
    UNKNOWN
};

struct UserCommand {
    double time_stamp;
    uint8_t safe_control_mode; //0 normal, 1 stand, 2 sit, 3 joint damping
    uint8_t target_mode;
    float forward_vel_scale = 0;
    float side_vel_scale = 0;
    float turnning_vel_scale = 0;
    float reserved_scale;
};
}  // namespace types
