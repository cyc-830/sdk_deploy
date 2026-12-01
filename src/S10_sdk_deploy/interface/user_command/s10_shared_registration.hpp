#pragma once
#include <rclcpp/node.hpp>

namespace s10_registration {
using Topics = rclcpp::node_interfaces::NodeTopicsInterface::SharedPtr;
using Statistics = std::shared_ptr<rclcpp::topic_statistics::SubscriptionTopicStatistics>;

template<class Tag = void>
Statistics CreateStatistics(rclcpp::Node& node, Topics& topics, const rclcpp::SubscriptionOptions& options);
template<class Tag = void>
rclcpp::SubscriptionBase::SharedPtr Register(
    rclcpp::Node& node, Topics& topics, const std::string& topic, const rclcpp::QoS& qos,
    const rclcpp::SubscriptionOptions& options, const rclcpp::SubscriptionFactory& factory);

template<class Message, class Callback>
std::shared_ptr<rclcpp::Subscription<Message>> Subscribe(
    rclcpp::Node& node, const std::string& topic, const rclcpp::QoS& qos, Callback&& callback,
    const rclcpp::SubscriptionOptions& options = rclcpp::SubscriptionOptions(),
    typename rclcpp::Subscription<Message>::MessageMemoryStrategyType::SharedPtr strategy =
        rclcpp::Subscription<Message>::MessageMemoryStrategyType::create_default()) {
    const auto resolved = rclcpp::extend_name_with_sub_namespace(topic, node.get_sub_namespace());
    auto topics = node.get_node_topics_interface();
    auto stats = CreateStatistics(node, topics, options);
    auto factory = rclcpp::create_subscription_factory<Message>(std::forward<Callback>(callback), options, strategy, stats);
    return std::dynamic_pointer_cast<rclcpp::Subscription<Message>>(Register(node, topics, resolved, qos, options, factory));
}
}
// Copyright 2016 Open Source Robotics Foundation, Inc.
// S10 adaptation: share registration and statistics setup across typed subscriptions.
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

namespace s10_registration {
template<class Tag>
Statistics CreateStatistics(rclcpp::Node& node_parameters, Topics& node_topics_interface,
                            const rclcpp::SubscriptionOptions& options) {
  using namespace rclcpp;
  std::shared_ptr<rclcpp::topic_statistics::SubscriptionTopicStatistics>
  subscription_topic_stats = nullptr;

  if (rclcpp::detail::resolve_enable_topic_statistics(
      options,
      *node_topics_interface->get_node_base_interface()))
  {
    if (options.topic_stats_options.publish_period <= std::chrono::milliseconds(0)) {
      throw std::invalid_argument(
              "topic_stats_options.publish_period must be greater than 0, specified value of " +
              std::to_string(options.topic_stats_options.publish_period.count()) + " ms");
    }

    std::shared_ptr<Publisher<statistics_msgs::msg::MetricsMessage>>
    publisher = rclcpp::detail::create_publisher<statistics_msgs::msg::MetricsMessage>(
      node_parameters,
      node_topics_interface,
      options.topic_stats_options.publish_topic,
      options.topic_stats_options.qos);

    subscription_topic_stats =
      std::make_shared<rclcpp::topic_statistics::SubscriptionTopicStatistics>(
      node_topics_interface->get_node_base_interface()->get_name(), publisher);

    std::weak_ptr<
      rclcpp::topic_statistics::SubscriptionTopicStatistics
    > weak_subscription_topic_stats(subscription_topic_stats);
    auto sub_call_back = [weak_subscription_topic_stats]() {
        auto subscription_topic_stats = weak_subscription_topic_stats.lock();
        if (subscription_topic_stats) {
          subscription_topic_stats->publish_message_and_reset_measurements();
        }
      };

    auto node_timer_interface = node_topics_interface->get_node_timers_interface();

    auto timer = create_wall_timer(
      std::chrono::duration_cast<std::chrono::nanoseconds>(
        options.topic_stats_options.publish_period),
      sub_call_back,
      options.callback_group,
      node_topics_interface->get_node_base_interface(),
      node_timer_interface
    );

    subscription_topic_stats->set_publisher_timer(timer);
  }

  return subscription_topic_stats;
}
template<class Tag>
rclcpp::SubscriptionBase::SharedPtr Register(rclcpp::Node& node_parameters, Topics& node_topics_interface,
    const std::string& topic_name, const rclcpp::QoS& qos, const rclcpp::SubscriptionOptions& options,
    const rclcpp::SubscriptionFactory& factory) {
  using namespace rclcpp;
  const rclcpp::QoS & actual_qos = options.qos_overriding_options.get_policy_kinds().size() ?
    rclcpp::detail::declare_qos_parameters(
    options.qos_overriding_options, node_parameters,
    node_topics_interface->resolve_topic_name(topic_name),
    qos, rclcpp::detail::SubscriptionQosParametersTraits{}) :
    qos;

  auto sub = node_topics_interface->create_subscription(topic_name, factory, actual_qos);
  node_topics_interface->add_subscription(sub, options.callback_group);
  return sub;
}
}
