#pragma once

#include <array>
#include <cstddef>
#include <string_view>

namespace s10_joint_order {
using Names = std::array<std::string_view, 16>;

inline constexpr Names robot = {
    "fl_hipx_joint", "fl_hipy_joint", "fl_knee_joint", "fl_wheel_joint",
    "fr_hipx_joint", "fr_hipy_joint", "fr_knee_joint", "fr_wheel_joint",
    "hl_hipx_joint", "hl_hipy_joint", "hl_knee_joint", "hl_wheel_joint",
    "hr_hipx_joint", "hr_hipy_joint", "hr_knee_joint", "hr_wheel_joint"
};
inline constexpr Names policy = {
    "fl_hipx_joint", "fl_hipy_joint", "fl_knee_joint",
    "fr_hipx_joint", "fr_hipy_joint", "fr_knee_joint",
    "hl_hipx_joint", "hl_hipy_joint", "hl_knee_joint",
    "hr_hipx_joint", "hr_hipy_joint", "hr_knee_joint",
    "fl_wheel_joint", "fr_wheel_joint", "hl_wheel_joint", "hr_wheel_joint"
};

// Each output position names one distinct slot in the input layout.
constexpr std::array<int, 16> indices(const Names& input, const Names& output) {
    std::array<int, 16> result{};
    std::array<bool, 16> used{};
    for (std::size_t out = 0; out < output.size(); ++out) {
        std::size_t in = 0;
        while (in < input.size() && input[in] != output[out]) {
            ++in;
        }
        if (in == input.size() || used[in]) {
            throw "S10 joint orders must contain the same 16 distinct joint names";
        }
        used[in] = true;
        result[out] = static_cast<int>(in);
    }
    return result;
}

inline constexpr auto robot_index_for_policy_slot = indices(robot, policy);
inline constexpr auto policy_index_for_robot_slot = indices(policy, robot);
}  // namespace s10_joint_order
