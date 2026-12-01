namespace s10_registration {
template Statistics CreateStatistics<void>(rclcpp::Node&, Topics&, const rclcpp::SubscriptionOptions&);
template rclcpp::SubscriptionBase::SharedPtr Register<void>(
    rclcpp::Node&, Topics&, const std::string&, const rclcpp::QoS&,
    const rclcpp::SubscriptionOptions&, const rclcpp::SubscriptionFactory&);
}
