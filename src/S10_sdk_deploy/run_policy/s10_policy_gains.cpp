#include "s10_policy_gains.h"

#ifdef S10_PUBLISH_POLICY_GAINS
// Reserve the immutable typed data extent in the link template.
static_assert(sizeof(S10PolicyGains) == 8 * sizeof(float));
__attribute__((section(".s10_policy_gains"), used)) const S10PolicyGains kS10PolicyGains = kS10DefaultGains;
#endif
