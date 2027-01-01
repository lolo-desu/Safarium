#pragma once
#include <cstddef>
#include <string>

namespace safarium {

std::string ExtractHostLower(const std::string& url);
bool IsTrackerOrAdHost(const std::string& host, const std::string& pageHost);
bool ShouldUpgradeToHTTPS(const std::string& url, std::string& upgradedOut);
size_t TrackerDomainCount() noexcept;

}  // namespace safarium
