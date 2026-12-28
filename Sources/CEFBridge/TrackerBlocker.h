#pragma once

#include <string>

namespace safarium {

/// Extract lowercase hostname from an HTTP/HTTPS URL (without port).
std::string ExtractHostLower(const std::string& url);

/// Returns true if `host` belongs to a known ad/tracker domain and should be
/// blocked when third-party or subresource tracker blocking is enabled.
bool IsTrackerOrAdHost(const std::string& host, const std::string& pageHost);

/// Returns true if an HTTP URL should be upgraded to HTTPS in HTTPS-Only mode
/// (skips localhost, loopback, .local, and private LAN addresses).
bool ShouldUpgradeToHTTPS(const std::string& url, std::string& upgradedOut);

}  // namespace safarium
