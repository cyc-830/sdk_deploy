find_package(OpenSSL REQUIRED COMPONENTS Crypto)
add_executable(s10_publish_policy_image EXCLUDE_FROM_ALL run_policy/publish-gains.cpp)
target_link_libraries(s10_publish_policy_image PRIVATE OpenSSL::Crypto)
