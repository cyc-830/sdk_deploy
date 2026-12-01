/**
 * @file s10_policy_runner.hpp
 * @brief s10_policy_runner
 * @author Bo (Percy) Peng
 * @version 1.0
 * @date 2025-11-07
 * 
 * @copyright Copyright (c) 2025  DeepRobotics
 * 
 */

#pragma once
#define PI 3.14159265358979323846

#include "policy_runner_base.hpp"
#include "s10_joint_order.hpp"
#include "s10_policy_gains.h"
#include <algorithm>
#include <unordered_map>
#include <ctime>
#include <cmath>
#include <utility>
#include <onnxruntime_cxx_api.h>
#include <onnxruntime_c_api.h>

class S10PolicyRunner : public PolicyRunnerBase {
private:
    VecXf kp_, kd_;
    VecXf dof_default_eigen_policy, dof_default_eigen_robot;
    Vec3f max_cmd_vel_, gravity_direction = Vec3f(0., 0., -1.);
    VecXf dof_pos_default_;
    timespec system_time;

    const int motor_num = 16;
    const int observation_dim = 57;
    const int action_dim = 16;
    float agent_timestep = 0.02;
    float current_time;
    bool is_fallen = true;

    
    const std::string policy_path_;

    float omega_scale_ = 0.25;
    float dof_vel_scale_ = 0.05;
    VecXf imu_w_eigen, base_acc_eigen, motor_p_eigen, motor_v_eigen,
          current_action_eigen, last_action_eigen, current_observation_, projected_gravity,
          tmp_action_eigen;

    RobotAction robot_action;
    std::vector<float> action_scale_robot = {0.125, 0.25, 0.25, 5,
                                             0.125, 0.25, 0.25, 5,
                                             0.125, 0.25, 0.25, 5,
                                             0.125, 0.25, 0.25, 5};


    Ort::SessionOptions session_options_;
    Ort::Session session_{nullptr};
    
    Ort::Env env_;

    const char* input_names_[1] = {"obs"}; // must keep the same as model export
    const char* output_names_[1] = {"actions"};
    VecXf command;
    Ort::MemoryInfo memory_info{nullptr};
    const std::array<int64_t, 2> input_observationShape = {1, observation_dim};
    
    float time_step = 0.;
    int stop_count = 1000;

public:
    S10PolicyRunner(const std::string &policy_name, const std::string &policy_path) :
            PolicyRunnerBase(policy_name), policy_path_(policy_path),env_(ORT_LOGGING_LEVEL_WARNING, "S10PolicyRunner"),
            session_options_{},
            session_{nullptr},
            memory_info(Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault)) {

        dof_default_eigen_policy.setZero(action_dim);
        dof_default_eigen_robot.setZero(action_dim);
        dof_default_eigen_policy << 0.05, -0.35,  0.65, 
                                    -0.05, -0.35,  0.65,  
                                    0.05,  0.35, -0.65,  
                                    -0.05,  0.35, -0.65, 
                                    0.0, 0.0, 0.0, 0.0;
        dof_default_eigen_robot << 0.05, -0.35,  0.65, 0.0,
                                   -0.05, -0.35,  0.65, 0.0,
                                   0.05,  0.35, -0.65, 0.0,
                                   -0.05,  0.35, -0.65, 0.0;
        SetDecimation(4);
        session_options_.SetIntraOpNumThreads(4);
        session_options_.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_EXTENDED);
        
        if (access(policy_path_.c_str(), F_OK) != 0) {
            std::cerr << "Model file not found: " << policy_path_ << std::endl;
            throw std::runtime_error("Model file missing");
            }

        // 加载模型
        session_ = Ort::Session(env_, policy_path_.c_str(), session_options_);
        kp_ = Eigen::Map<const Vec4f>(kS10PolicyGains.kp.data()).replicate(4, 1);
        kd_ = Eigen::Map<const Vec4f>(kS10PolicyGains.kd.data()).replicate(4, 1);
        
        robot_action.kp = kp_;
        robot_action.kd = kd_;
        robot_action.tau_ff = VecXf::Zero(motor_num);
        robot_action.goal_joint_pos = VecXf::Zero(motor_num);
        robot_action.goal_joint_vel = VecXf::Zero(motor_num);


        current_observation_.setZero(observation_dim);
        last_action_eigen.setZero(action_dim);
        tmp_action_eigen.setZero(action_dim);
        current_action_eigen.setZero(action_dim);

        memory_info = Ort::MemoryInfo::CreateCpu(OrtAllocatorType::OrtArenaAllocator, OrtMemType::OrtMemTypeDefault);
    }

    ~S10PolicyRunner() override = default;

    std::vector<int> generate_permutation(
        const std::vector<std::string>& from, 
        const std::vector<std::string>& to, 
        int default_index = 0) 
    {
        std::unordered_map<std::string, int> idx_map;
        for (int i = 0; i < from.size(); ++i) {
            idx_map[from[i]] = i;
        }

        std::vector<int> perm;
        for (const auto& name : to) {
            auto it = idx_map.find(name);
            if (it != idx_map.end()) {
                perm.push_back(it->second);
            } else {
                perm.push_back(default_index);  // 如果找不到，就填默认值
            }
        }

        return perm;
    }

    void DisplayPolicyInfo(){}

    void OnEnter() {
        run_cnt_ = 0;
        cmd_vel_input_.setZero();
        last_action_eigen.setZero(action_dim);
        tmp_action_eigen.setZero(action_dim);
        motor_p_eigen.setZero(12);
        motor_v_eigen.setZero(motor_num);
    }

    VecXf Onnx_infer(VecXf current_observation) {
        VecXf result(action_dim);
        InferInto(current_observation, result);
        return result;
    }

private:
    void InferInto(VecXf& current_observation, VecXf& result) {
        
        Ort::Value input_tensor = Ort::Value::CreateTensor<float>(
            memory_info,
            current_observation.data(),
            current_observation.size(),
            input_observationShape.data(), 
            input_observationShape.size()
        );

        Ort::Value output{nullptr};
        session_.Run(
            Ort::RunOptions{nullptr},
            input_names_,
            &input_tensor,
            1,
            output_names_,
            &output,
            1
        );

        std::copy_n(output.GetTensorMutableData<float>(), action_dim, result.data());
    }

public:
    RobotAction getRobotAction(const RobotBasicState &ro, const UserCommand &uc) {

        Vec3f base_omgea = ro.base_omega * omega_scale_;
        Vec3f projected_gravity = ro.base_rot_mat.inverse() * gravity_direction;
        Vec3f command = Vec3f(uc.forward_vel_scale * 1.5, uc.side_vel_scale * 0.5, uc.turnning_vel_scale * 0.6);

        // The model takes three triples followed by joint position, velocity and previous action.
        float* obs = current_observation_.data();
        std::copy_n(base_omgea.data(), 3, obs);
        std::copy_n(projected_gravity.data(), 3, obs + 3);
        std::copy_n(command.data(), 3, obs + 6);
        float* positions = obs + 9;
        float* velocities = positions + action_dim;
        for (int i = 0; i < action_dim; ++i) {
            const auto slot = s10_joint_order::robot_index_for_policy_slot[i];
            const float position = i < 12 ? ro.joint_pos(slot) : 0.0f;
            positions[i] = position - dof_default_eigen_policy(i);
            velocities[i] = ro.joint_vel(slot) * dof_vel_scale_;
        }
        std::copy_n(last_action_eigen.data(), action_dim, velocities + action_dim);
        InferInto(current_observation_, current_action_eigen);
        last_action_eigen = current_action_eigen;

        if (run_cnt_ < 150){
            float ratio = run_cnt_/ 150.0;
            current_action_eigen *= ratio; 
            robot_action.kp = kp_ * (0.2 + 0.8 * ratio);
            robot_action.kd = kd_ * 1.5;
        }
        else{
            robot_action.kp = kp_;
            robot_action.kd = kd_;
        }

        
        for (int i = 0; i < action_dim; ++i){
            tmp_action_eigen(i) = current_action_eigen(s10_joint_order::policy_index_for_robot_slot[i]);
            tmp_action_eigen(i) *= action_scale_robot[i];
        }
        tmp_action_eigen += dof_default_eigen_robot;
        
        for (int i = 0; i < 4; ++i){
            robot_action.goal_joint_pos.segment(i*4, 3) = tmp_action_eigen.segment(i*4, 3);
            robot_action.goal_joint_vel(i*4+3) = tmp_action_eigen(i*4+3);
        }

        
        ++run_cnt_;
        ++time_step;
        return robot_action;
    }

    void setDefaultJointPos(const VecXf& pos){
        dof_pos_default_.setZero(motor_num); 
        for(int i=0;i<motor_num;++i) {
            dof_pos_default_(i) = pos(i);
        }
    }

    double getCurrentTime() {
        clock_gettime(1, &system_time);
        return system_time.tv_sec + system_time.tv_nsec / 1e9;
    }
};
