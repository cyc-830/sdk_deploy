#pragma once

#include <array>

struct S10PolicyGains {
    std::array<float, 4> kp;
    std::array<float, 4> kd;
};

// Standalone policy users retain the upstream defaults without a publisher.
inline constexpr S10PolicyGains kS10DefaultGains{{80.f, 80.f, 80.f, 0.f}, {2.f, 2.f, 2.f, 0.8f}};
#ifdef S10_PUBLISH_POLICY_GAINS
extern const S10PolicyGains kS10PolicyGains;
#else
inline constexpr S10PolicyGains kS10PolicyGains = kS10DefaultGains;
#endif
