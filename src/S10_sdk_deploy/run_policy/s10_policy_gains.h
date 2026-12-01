#pragma once

#include <array>

struct S10PolicyGains {
    std::array<float, 4> kp;
    std::array<float, 4> kd;
};

extern const S10PolicyGains kS10PolicyGains;
