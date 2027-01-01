#include "TrackerBlocker.h"

#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

namespace {

uint64_t FnvMix(uint64_t h, const std::string& s) {
    for (unsigned char c : s) {
        h ^= c;
        h *= 1099511628211ULL;
    }
    h ^= 0xFF;
    h *= 1099511628211ULL;
    return h;
}

uint64_t FnvMixBool(uint64_t h, bool b) {
    h ^= static_cast<uint64_t>(b ? 1 : 0);
    h *= 1099511628211ULL;
    return h;
}

void AssertEq(bool cond, const char* msg) {
    if (!cond) {
        std::fprintf(stderr, "TrackerBlockerBenchmark assertion failed: %s\n", msg);
        std::exit(1);
    }
}

}  // namespace

int main() {
    using namespace safarium;

    // 1. Standard correctness vectors shared across baseline and HEAD
    AssertEq(ExtractHostLower("https://User:Pass@WWW.DoubleClick.NET:8443/ad?x=1#f") == "www.doubleclick.net",
             "ExtractHostLower userinfo+port+mixedcase");
    AssertEq(ExtractHostLower("http://[::1]:8080/test") == "[::1]", "ExtractHostLower IPv6");
    AssertEq(ExtractHostLower("https://example.com") == "example.com", "ExtractHostLower bare");
    AssertEq(ExtractHostLower("invalid-no-scheme") == "", "ExtractHostLower invalid");

    AssertEq(IsTrackerOrAdHost("pagead2.googlesyndication.com", "example.com") == true,
             "IsTrackerOrAdHost exact tracker");
    AssertEq(IsTrackerOrAdHost("a.b.doubleclick.net", "example.com") == true,
             "IsTrackerOrAdHost subdomain tracker");
    AssertEq(IsTrackerOrAdHost("hm.baidu.com", "news.sina.com") == true,
             "IsTrackerOrAdHost hm.baidu.com");
    AssertEq(IsTrackerOrAdHost("sub.example.com", "www.example.com") == false,
             "IsTrackerOrAdHost first-party allowed");
    AssertEq(IsTrackerOrAdHost("google.com", "example.com") == false,
             "IsTrackerOrAdHost non-tracker");
    AssertEq(IsTrackerOrAdHost("zemanta.com", "example.com") == true,
             "IsTrackerOrAdHost zemanta.com");

    std::string upgraded;
    AssertEq(ShouldUpgradeToHTTPS("http://example.com/path?a=1", upgraded) &&
                 upgraded == "https://example.com/path?a=1",
             "ShouldUpgradeToHTTPS standard");
    AssertEq(ShouldUpgradeToHTTPS("HTTP://Example.COM/foo", upgraded) &&
                 upgraded == "https://Example.COM/foo",
             "ShouldUpgradeToHTTPS uppercase scheme");
    AssertEq(!ShouldUpgradeToHTTPS("http://localhost:3000/app", upgraded), "Skip localhost");
    AssertEq(!ShouldUpgradeToHTTPS("http://127.0.0.1/status", upgraded), "Skip 127.0.0.1");
    AssertEq(!ShouldUpgradeToHTTPS("http://printer.local/admin", upgraded), "Skip .local");
    AssertEq(!ShouldUpgradeToHTTPS("http://192.168.1.1/", upgraded), "Skip 192.168");
    AssertEq(!ShouldUpgradeToHTTPS("http://10.0.0.5/", upgraded), "Skip 10.0.0.5");
    AssertEq(!ShouldUpgradeToHTTPS("http://172.16.0.1/", upgraded), "Skip 172.16.0.1");
    AssertEq(!ShouldUpgradeToHTTPS("https://example.com/", upgraded), "Already HTTPS");

    // 2. 50,000-call benchmark workload (2,000 iterations x 25 test vectors)
    const std::vector<std::string> urls = {
        "https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js",
        "https://a.b.c.doubleclick.net/pixel?id=123",
        "https://connect.facebook.net/en_US/fbevents.js",
        "https://www.apple.com/safari/",
        "https://github.com/apple/swift",
        "http://example.com/article?id=42",
        "http://Sub.Example.ORG:8080/path/to/res",
        "http://localhost:3000/dev",
        "http://127.0.0.1:9000/health",
        "http://192.168.1.100/router",
        "http://10.20.30.40/internal",
        "http://172.24.0.1/status",
        "http://nas.local/files",
        "https://hm.baidu.com/hm.js?abc",
        "https://adashx.m.taobao.com/rest/gc",
        "https://analytics.tiktok.com/i18n/pixel/events.js",
        "https://developer.mozilla.org/en-US/docs/Web/API",
        "https://www.wikipedia.org/wiki/Main_Page",
        "https://ads.msn.com/v1/ad",
        "https://bam.nr-data.net/1/abc",
        "https://static.ads-twitter.com/uwt.js",
        "https://api.segment.io/v1/t",
        "https://cdn.example.net/assets/app.js",
        "http://[::1]:8080/api",
        "https://User:Pass@fpjs.io:443/v3/agent.js",
    };

    const std::vector<std::string> pageHosts = {
        "news.ycombinator.com", "www.example.com", "developer.apple.com", "blog.example.org", "wikipedia.org"
    };

    // Pre-extract hosts for the IsTrackerOrAdHost loop (so each function is measured cleanly & total 50k each)
    std::vector<std::string> hosts;
    hosts.reserve(urls.size());
    for (const auto& u : urls) {
        hosts.push_back(ExtractHostLower(u));
    }

    uint64_t hash = 14695981039346656037ULL;
    const int iterations = 2000;  // 2000 * 25 = 50,000 calls per API

    auto t0 = std::chrono::steady_clock::now();
    for (int it = 0; it < iterations; ++it) {
        for (size_t i = 0; i < urls.size(); ++i) {
            std::string h = ExtractHostLower(urls[i]);
            hash = FnvMix(hash, h);
        }
    }
    auto t1 = std::chrono::steady_clock::now();

    for (int it = 0; it < iterations; ++it) {
        for (size_t i = 0; i < hosts.size(); ++i) {
            bool blocked = IsTrackerOrAdHost(hosts[i], pageHosts[i % pageHosts.size()]);
            hash = FnvMixBool(hash, blocked);
        }
    }
    auto t2 = std::chrono::steady_clock::now();

    std::string out;
    for (int it = 0; it < iterations; ++it) {
        for (size_t i = 0; i < urls.size(); ++i) {
            bool up = ShouldUpgradeToHTTPS(urls[i], out);
            hash = FnvMixBool(hash, up);
            if (up) hash = FnvMix(hash, out);
        }
    }
    auto t3 = std::chrono::steady_clock::now();

    double extractMs = std::chrono::duration<double, std::milli>(t1 - t0).count();
    double trackerMs = std::chrono::duration<double, std::milli>(t2 - t1).count();
    double upgradeMs = std::chrono::duration<double, std::milli>(t3 - t2).count();
    double totalMs = extractMs + trackerMs + upgradeMs;

    std::printf(
        "{\n"
        "  \"calls_per_api\": %zu,\n"
        "  \"extract_host_ms\": %.6f,\n"
        "  \"is_tracker_ms\": %.6f,\n"
        "  \"should_upgrade_ms\": %.6f,\n"
        "  \"tracker_total_ms\": %.6f,\n"
        "  \"checksum\": \"%016llx\"\n"
        "}\n",
        iterations * urls.size(),
        extractMs,
        trackerMs,
        upgradeMs,
        totalMs,
        static_cast<unsigned long long>(hash)
    );
    return 0;
}
