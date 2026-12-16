#include "s10_interface.hpp"

DdsInterface::DdsInterface(const std::string &robot_name, const int &dof_num) : RobotInterface(robot_name, dof_num) {
    std::cout << robot_name << " is using Ecan Hardware Interface" << std::endl;
    joint_pos_ = VecXf::Zero(dof_num_);
    joint_vel_ = VecXf::Zero(dof_num_);
    joint_tau_ = VecXf::Zero(dof_num_);
    motor_temperture_ = VecXf::Zero(dof_num_);
    driver_temperture_ = VecXf::Zero(dof_num_);

    pos_offset_ = new float[dof_num_];
    joint_dir_ = new float[dof_num_];
    data_updated_ = new bool[dof_num_];
    joint_config_ = new JointConfig[dof_num_];
    control_word = new uint16_t[4];

    driver_status_.resize(dof_num_);
    joint_data_id_.resize(dof_num_);
    battery_data_.resize(interface::BATTERY_DATA_SIZE);

    joint_cmd_pub_ = node_->create_publisher<drdds::msg::JointsDataCmd>("/JOINTS_CMD", 10);
    joint_data_sub_ = node_->create_subscription<drdds::msg::JointsData>("/JOINTS_DATA", rclcpp::QoS(10).best_effort(),
                                std::bind(&DdsInterface::Handler, this,std::placeholders::_1));
    SubscribeSensors();

    sleep(1);

    control_word[0] = kIndexDisable;
    control_word[1] = kIndexErrorReset;
    control_word[2] = kIndexEnable;
    control_word[3] = kIndexGetStatusWord;
    ResetJointError();
}

S10Interface::S10Interface(const std::string &robot_name) : DdsInterface(robot_name, 16) {
    battery_data_.resize(2 * interface::BATTERY_DATA_SIZE);

    float init_pos_offset[16] =
                        {-35, -145, 156, 0.,
                         35, -145, 156, 0,
                         -35, 145, -156, 0,
                         35, 145, -156, 0};
    float joint_dir[16] = {1, 1, -1, 1,
                           1, -1, 1, -1,
                           -1, 1, -1, 1.,
                           -1, -1, 1, -1};
    for (int i = 0; i < dof_num_; ++i) {
        pos_offset_[i] = init_pos_offset[i];
        joint_dir_[i] = joint_dir[i];
        data_updated_[i] = false;
        joint_config_[i].dir = joint_dir_[i];
        joint_config_[i].offset = Deg2Rad(pos_offset_[i]);
    }
}

S10Interface::~S10Interface() = default;
