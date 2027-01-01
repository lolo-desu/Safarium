// INV_021.cpp
// Formal verifier for INV-021:
//   TrackerBlocker Domain Boundary, Multi-Label Public Suffix & Strict RFC1918 IPv4 Filtering.

#include "TrackerBlocker.h"
#include "property_test_kit.hpp"

#include <array>
#include <cctype>
#include <string>
#include <string_view>
#include <unordered_set>
#include <vector>

namespace {

constexpr std::array<std::string_view, 156> kExpectedTrackerDomains = {{
    "33across.com", "51.la", "aax.amazon-adsystem.com", "acjs.aliyun.com", "adashx.m.taobao.com",
    "addthis.com", "adform.net", "adjust.com", "admaster.com.cn", "adnxs.com",
    "adroll.com", "ads-twitter.com", "ads.msn.com", "ads.tiktok.com", "adsafeprotected.com",
    "adservice.google.com", "adsrvr.org", "advertising.com", "alb.reddit.com", "alog.umeng.com",
    "amazon-adsystem.com", "amplitude.com", "an.facebook.com", "analytics.tiktok.com", "analytics.twitter.com",
    "app.link", "appsflyer.com", "bam.nr-data.net", "bat.bing.com", "beacon.qq.com",
    "bidswitch.net", "bluekai.com", "branch.io", "braze.com", "c.bing.com",
    "casalemedia.com", "chartbeat.com", "chartbeat.net", "clarity.ms", "cnzz.com",
    "connect.facebook.net", "contextweb.com", "cpro.baidu.com", "crazyegg.com", "criteo.com",
    "criteo.net", "ct.pinterest.com", "demdex.net", "doubleclick.net", "doubleverify.com",
    "drift.com", "dup.baidustatic.com", "e.qq.com", "eclick.baidu.com", "events.redditmedia.com",
    "everesttech.net", "exelator.com", "fingerprintjs.com", "fls-na.amazon.com", "fpjs.io",
    "fullstory.com", "fundingchoicesmessages.google.com", "gdt.qq.com", "gm.mmstat.com", "google-analytics.com",
    "googleadservices.com", "googlesyndication.com", "googletagmanager.com", "googletagservices.com", "graph.facebook.com",
    "gumgum.com", "heapanalytics.com", "hm.baidu.com", "hotjar.com", "hotjar.io",
    "hs-analytics.net", "hs-scripts.com", "hsadspixel.net", "hubspot.com", "indexww.com",
    "inspectlet.com", "intercom.io", "ipify.org", "irs01.com", "js.users.51.la",
    "kissmetrics.com", "kochava.com", "krxd.net", "lijit.com", "log.mmstat.com",
    "logrocket.io", "marketo.net", "mathtag.com", "media.net", "mgid.com",
    "miaozhen.com", "mixpanel.com", "mktoresp.com", "mmstat.com", "moatads.com",
    "mouseflow.com", "mparticle.com", "newrelic.com", "nr-data.net", "omtrdc.net",
    "onesignal.com", "openx.net", "optimizely.com", "outbrain.com", "outbrainimg.com",
    "p.tanx.com", "pagead2.googlesyndication.com", "pardot.com", "pendo.io", "pingjs.qq.com",
    "pixel.facebook.com", "pos.baidu.com", "pubmatic.com", "pulsepoint.com", "px.ads.linkedin.com",
    "quantserve.com", "revcontent.com", "rlcdn.com", "rubiconproject.com", "s.cnzz.net",
    "salesforceiq.com", "sc-static.net", "scorecardresearch.com", "segment.com", "segment.io",
    "serving-sys.com", "sharethis.com", "sharethrough.com", "singular.net", "sizmek.com",
    "smartadserver.com", "snap.licdn.com", "sovrn.com", "spotxchange.com", "static.ads-twitter.com",
    "stickyadstv.com", "taboola.com", "taboolasyndication.com", "tanx.com", "teads.tv",
    "tpc.googlesyndication.com", "tr.snapchat.com", "tremorhub.com", "triplelift.com", "turn.com",
    "umeng.com", "undertone.com", "vidible.tv", "vwo.com", "yieldmo.com",
    "zemanta.com"
}};

constexpr std::array<std::string_view, 91> kMultiLabelPsls = {{
    "ac.cn", "ac.in", "ac.jp", "ac.kr", "ac.nz", "ac.uk", "ac.za", "ad.jp", "bj.cn",
    "co.at", "co.id", "co.il", "co.in", "co.jp", "co.ke", "co.kr", "co.nz", "co.th",
    "co.uk", "co.za", "com.ar", "com.au", "com.br", "com.cn", "com.eg", "com.es", "com.hk",
    "com.mx", "com.my", "com.ng", "com.ph", "com.pk", "com.pl", "com.ru", "com.sa", "com.sg",
    "com.tr", "com.tw", "com.ua", "com.vn", "ed.jp", "edu.au", "edu.br", "edu.cn", "edu.hk",
    "edu.tw", "edu.uk", "eu.org", "firm.in", "gen.in", "go.jp", "go.kr", "gov.au", "gov.br",
    "gov.cn", "gov.hk", "gov.in", "gov.tw", "gov.uk", "gr.jp", "idv.hk", "idv.tw", "ind.in",
    "ltd.uk", "me.uk", "ne.jp", "ne.kr", "net.au", "net.br", "net.cn", "net.hk", "net.in",
    "net.nz", "net.tw", "net.uk", "or.jp", "or.kr", "org.au", "org.br", "org.cn", "org.hk",
    "org.il", "org.in", "org.nz", "org.tw", "org.uk", "org.za", "pe.kr", "plc.uk", "re.kr",
    "sh.cn",
}};

std::string toUpperAscii(std::string_view s) {
    std::string out(s);
    for (char& c : out) {
        c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    }
    return out;
}

std::string makeIPv4Url(int a, int b, int c, int d, bool trailingDot = false, const char* path = "/") {
    std::string url = "http://";
    url += std::to_string(a);
    url.push_back('.');
    url += std::to_string(b);
    url.push_back('.');
    url += std::to_string(c);
    url.push_back('.');
    url += std::to_string(d);
    if (trailingDot) url.push_back('.');
    url += path;
    return url;
}

constexpr bool expectedIsLocalOrPrivateIPv4(int a, int b, int c, int d) noexcept {
    if (a == 127) return true;                                  // 127.0.0.0/8
    if (a == 10) return true;                                   // 10.0.0.0/8
    if (a == 192 && b == 168) return true;                      // 192.168.0.0/16
    if (a == 172 && b >= 16 && b <= 31) return true;            // 172.16.0.0/12
    if (a == 0 && b == 0 && c == 0 && d == 0) return true;      // 0.0.0.0
    return false;
}

void assertUpgradeExpectation(const std::string& url, bool shouldUpgrade, const char* context) {
    std::string upgraded;
    bool got = safarium::ShouldUpgradeToHTTPS(url, upgraded);
    PTK_ASSERT(got == shouldUpgrade,
               std::string(context) + ": url=" + url + " expected=" + (shouldUpgrade ? "true" : "false") +
               " got=" + (got ? "true" : "false"));
    if (shouldUpgrade) {
        std::string expected = "https://" + url.substr(7);
        PTK_ASSERT(upgraded == expected,
                   std::string(context) + ": upgraded mismatch url=" + url + " got=" + upgraded);
    }
}

void verifyAll156TrackerBoundaries() {
    PTK_ASSERT(safarium::TrackerDomainCount() == kExpectedTrackerDomains.size(),
               "TrackerDomainCount() must equal 156");

    std::unordered_set<std::string> domainSet;
    domainSet.reserve(kExpectedTrackerDomains.size() * 2);
    for (std::string_view d : kExpectedTrackerDomains) {
        domainSet.emplace(d);
    }
    PTK_ASSERT(domainSet.size() == 156, "All 156 tracker domains must be unique");

    auto hasProperTrackerSuffix = [&](const std::string& host) -> bool {
        size_t pos = 0;
        while ((pos = host.find('.', pos)) != std::string::npos) {
            ++pos;
            if (pos >= host.size()) break;
            if (domainSet.count(host.substr(pos)) > 0) return true;
        }
        return false;
    };

    for (std::string_view sv : kExpectedTrackerDomains) {
        std::string d(sv);

        // 1. Exact tracker domain blocked on third-party page and empty pageHost.
        PTK_ASSERT(safarium::IsTrackerOrAdHost(d, "unrelated-site.org"),
                   "Exact tracker domain not blocked: " + d);
        PTK_ASSERT(safarium::IsTrackerOrAdHost(d, ""),
                   "Exact tracker domain not blocked with empty pageHost: " + d);

        // 2. Subdomains & case-folding & trailing-dot blocked.
        std::string sub = "sub." + d;
        std::string deep = "a.b.c." + d;
        std::string upperSub = toUpperAscii(sub) + ".";
        PTK_ASSERT(safarium::IsTrackerOrAdHost(sub, "unrelated-site.org"),
                   "Subdomain tracker not blocked: " + sub);
        PTK_ASSERT(safarium::IsTrackerOrAdHost(deep, "unrelated-site.org"),
                   "Deep subdomain tracker not blocked: " + deep);
        PTK_ASSERT(safarium::IsTrackerOrAdHost(upperSub, "unrelated-site.org"),
                   "Uppercase trailing-dot tracker not blocked: " + upperSub);

        // 3. First-party isolation: tracker on its own site is NOT blocked.
        PTK_ASSERT(!safarium::IsTrackerOrAdHost(d, d),
                   "Exact same-host should not be blocked: " + d);
        PTK_ASSERT(!safarium::IsTrackerOrAdHost(sub, d),
                   "Same-site subdomain should not be blocked: " + sub + " on " + d);
        PTK_ASSERT(!safarium::IsTrackerOrAdHost(d, "www." + d),
                   "Same-site www pageHost should not block tracker: " + d);

        // 4. Label boundary: prepending "not" without a dot must NOT match `d` itself.
        std::string notHost = "not" + d;
        if (!hasProperTrackerSuffix(notHost)) {
            PTK_ASSERT(!safarium::IsTrackerOrAdHost(notHost, "unrelated-site.org"),
                       "Lookalike prefix without dot boundary must not be blocked: " + notHost);
            PTK_ASSERT(!safarium::IsTrackerOrAdHost("sub." + notHost, "unrelated-site.org"),
                       "Subdomain of lookalike prefix must not be blocked: sub." + notHost);
        } else {
            // Even when `d` is a subdomain of another tracker (e.g. aax.amazon-adsystem.com),
            // breaking the boundary of the root tracker label must not be blocked.
            size_t firstDot = d.find('.');
            while (firstDot != std::string::npos) {
                std::string suffix = d.substr(firstDot + 1);
                if (!hasProperTrackerSuffix("not" + suffix) && domainSet.count("not" + suffix) == 0) {
                    std::string mutated = d.substr(0, firstDot + 1) + "not" + suffix;
                    PTK_ASSERT(!safarium::IsTrackerOrAdHost(mutated, "unrelated-site.org"),
                               "Mutated root label must not be blocked: " + mutated);
                    break;
                }
                firstDot = d.find('.', firstDot + 1);
            }
        }
    }

    // Explicit canonical boundary check from spec.
    PTK_ASSERT(!safarium::IsTrackerOrAdHost("notdoubleclick.net", "example.com"),
               "notdoubleclick.net must never be blocked");
    PTK_ASSERT(!safarium::IsTrackerOrAdHost("sub.notdoubleclick.net", "example.com"),
               "sub.notdoubleclick.net must never be blocked");
    PTK_ASSERT(!safarium::IsTrackerOrAdHost(".doubleclick.net", "example.com"),
               "Leading empty label .doubleclick.net must not be treated as valid tracker host");
    PTK_ASSERT(safarium::IsTrackerOrAdHost("sub.doubleclick.net", "example.com"),
               "sub.doubleclick.net must always be blocked on third-party site");
}

void verifyMultiLabelPublicSuffixIsolation() {
    // Multi-label PSL third-party trackers must STILL be blocked even when pageHost shares the PSL.
    PTK_ASSERT(safarium::IsTrackerOrAdHost("admaster.com.cn", "www.news.com.cn"),
               "admaster.com.cn on www.news.com.cn must be blocked");
    PTK_ASSERT(safarium::IsTrackerOrAdHost("sub.admaster.com.cn", "news.com.cn"),
               "sub.admaster.com.cn on news.com.cn must be blocked");
    PTK_ASSERT(safarium::IsTrackerOrAdHost("admaster.com.cn", "www.bbc.co.uk"),
               "admaster.com.cn on www.bbc.co.uk must be blocked");
    PTK_ASSERT(safarium::IsTrackerOrAdHost("doubleclick.net", "www.bbc.co.uk"),
               "doubleclick.net on www.bbc.co.uk must be blocked");
    PTK_ASSERT(safarium::IsTrackerOrAdHost("google-analytics.com", "www.abc.com.au"),
               "google-analytics.com on www.abc.com.au must be blocked");
    PTK_ASSERT(safarium::IsTrackerOrAdHost("criteo.com", "www.yahoo.co.jp"),
               "criteo.com on www.yahoo.co.jp must be blocked");

    // True same-site on multi-label PSL & standard TLD must NOT be blocked.
    PTK_ASSERT(!safarium::IsTrackerOrAdHost("sub.admaster.com.cn", "admaster.com.cn"),
               "sub.admaster.com.cn on admaster.com.cn is first-party");
    PTK_ASSERT(!safarium::IsTrackerOrAdHost("sub.admaster.com.cn", "www.admaster.com.cn"),
               "sub.admaster.com.cn on www.admaster.com.cn is first-party");
    PTK_ASSERT(!safarium::IsTrackerOrAdHost("sub.doubleclick.net", "doubleclick.net"),
               "sub.doubleclick.net on doubleclick.net is first-party");
    PTK_ASSERT(!safarium::IsTrackerOrAdHost("a.b.doubleclick.net", "WWW.DOUBLECLICK.NET."),
               "Case/dot-normalized same-site doubleclick.net must be first-party");

    // Leading-dot PSL edge case (d2 == 0 underflow regression check).
    PTK_ASSERT(safarium::IsTrackerOrAdHost("admaster.com.cn", ".com.cn"),
               "admaster.com.cn on .com.cn must remain blocked without RegistrableDomain underflow");
    PTK_ASSERT(!safarium::IsTrackerOrAdHost(".admaster.com.cn", "example.com"),
               "Leading-dot .admaster.com.cn must be rejected");

    // Every PSL entry tested with unrelated site sharing that PSL vs tracker on com.cn.
    for (std::string_view psl : kMultiLabelPsls) {
        std::string page = "www.publisher." + std::string(psl);
        PTK_ASSERT(safarium::IsTrackerOrAdHost("admaster.com.cn", page),
                   "admaster.com.cn must be blocked on " + page);
        PTK_ASSERT(safarium::IsTrackerOrAdHost("sub.doubleclick.net", page),
                   "sub.doubleclick.net must be blocked on " + page);
    }
}

void verifyExhaustiveIPv4AndLocalHostUpgradeRules() {
    // 1. All 65,536 /16 prefixes (a.b.c.d) for representative (c, d) values.
    constexpr std::array<std::pair<int, int>, 3> kRepSuffixes = {{{0, 0}, {0, 1}, {255, 255}}};
    for (int a = 0; a <= 255; ++a) {
        for (int b = 0; b <= 255; ++b) {
            for (const auto& [c, d] : kRepSuffixes) {
                bool priv = expectedIsLocalOrPrivateIPv4(a, b, c, d);
                assertUpgradeExpectation(makeIPv4Url(a, b, c, d), !priv, "IPv4 /16 sweep");
            }
        }
    }

    // 2. Exhaustive 192.168.0.0/16 (all 65,536 addresses) must NEVER upgrade.
    for (int c = 0; c <= 255; ++c) {
        for (int d = 0; d <= 255; ++d) {
            assertUpgradeExpectation(makeIPv4Url(192, 168, c, d), false, "192.168.0.0/16");
        }
    }

    // 3. Exhaustive 172.15..32 boundary across all third octets (c=0..255) and boundary d.
    for (int b = 15; b <= 32; ++b) {
        bool priv = (b >= 16 && b <= 31);
        for (int c = 0; c <= 255; ++c) {
            for (int d : {0, 1, 128, 255}) {
                assertUpgradeExpectation(makeIPv4Url(172, b, c, d), !priv, "172.15..32 boundary");
            }
        }
    }

    // 4. Exhaustive 0.0.0.0..255: only 0.0.0.0 is exempted; 0.0.0.1..255 upgrade.
    for (int d = 0; d <= 255; ++d) {
        assertUpgradeExpectation(makeIPv4Url(0, 0, 0, d), d != 0, "0.0.0.x");
    }

    // 5. Special hostnames, trailing dots, ports, userinfo, IPv6, and malformed lookalikes.
    const std::vector<std::string> kNeverUpgrade = {
        "http://localhost/app",
        "http://localhost./app",
        "http://LOCALHOST/app",
        "http://LOCALHOST.:8080/app?x=1",
        "http://sub.localhost/app",
        "http://printer.local/admin",
        "http://nas.local./share",
        "http://MyDevice.LOCAL:8000/",
        "http://[::1]/",
        "http://[::1]:8080/health",
        "http://[::1]evil.com/",
        "http://a@b@localhost/",
        "http://user:pass@localhost:3000/api",
        "http://user@127.0.0.1:9000/metrics",
        "http://127.0.0.1./status",
        "http://10.0.0.1./x",
        "http://192.168.1.1./x",
        "http://172.16.0.1./x",
        "http://0.0.0.0:8080/",
        "https://example.com/already-https",
        "ftp://example.com/not-http",
        "http://",
    };
    for (const auto& u : kNeverUpgrade) {
        assertUpgradeExpectation(u, false, "NeverUpgrade list");
    }

    PTK_ASSERT(safarium::ExtractHostLower("http://[::1]evil.com/") == "",
               "Malformed IPv6 authority [::1]evil.com must yield empty host");
    PTK_ASSERT(safarium::ExtractHostLower("http://a@b@localhost/") == "localhost",
               "Multiple '@' in authority must use last '@' before host");

    const std::vector<std::string> kAlwaysUpgrade = {
        "http://172.15.255.255/",
        "http://172.15.0.1/",
        "http://172.32.0.0/",
        "http://172.32.0.1:8080/path",
        "http://172.16evil.com/",
        "http://172.16evil.com/login",
        "http://172.31evil.com/",
        "http://10.evil.com/",
        "http://10.0.0.1.evil.com/",
        "http://192.168.evil.com/",
        "http://192.168.1.1.evil.com/",
        "http://127.0.0.1.evil.com/",
        "http://172.16.0.1.evil.com/",
        "http://172.16.0/",
        "http://172.16.0.256/",
        "http://172.16.0.1.2/",
        "http://localhost.evil.com/",
        "http://local/",
        "http://.local/",
        "http://local.example.com/",
        "http://192.167.1.1/",
        "http://192.169.1.1/",
        "http://126.255.255.255/",
        "http://128.0.0.1/",
        "http://9.255.255.255/",
        "http://11.0.0.1/",
        "HTTP://Example.COM/foo?bar=1#baz",
    };
    for (const auto& u : kAlwaysUpgrade) {
        assertUpgradeExpectation(u, true, "AlwaysUpgrade list");
    }
}

void verifyRandomizedTrial(safarium::ptk::SplitMix64& prng, int trial) {
    if (trial == 0) {
        verifyAll156TrackerBoundaries();
        verifyMultiLabelPublicSuffixIsolation();
        verifyExhaustiveIPv4AndLocalHostUpgradeRules();
    }

    // Randomized property-based verification on every trial.
    static const std::array<int, 16> kBoundaryFirstOctets = {{
        0, 9, 10, 11, 126, 127, 128, 172, 192, 1, 8, 93, 104, 151, 198, 223
    }};
    int a = prng.nextBool(0.5)
                ? kBoundaryFirstOctets[static_cast<size_t>(prng.nextInt(0, 15))]
                : static_cast<int>(prng.nextInt(0, 255));
    int b = (a == 172) ? static_cast<int>(prng.nextInt(14, 33))
                       : ((a == 192) ? static_cast<int>(prng.nextInt(167, 169))
                                     : (a == 0 ? 0 : static_cast<int>(prng.nextInt(0, 255))));
    int c = (a == 0) ? 0 : static_cast<int>(prng.nextInt(0, 255));
    int d = (a == 0 && prng.nextBool(0.5)) ? 0 : static_cast<int>(prng.nextInt(0, 255));

    bool expectedUpgrade = !expectedIsLocalOrPrivateIPv4(a, b, c, d);
    std::string url = makeIPv4Url(a, b, c, d, prng.nextBool(0.25), "/api/v1?x=1");
    assertUpgradeExpectation(url, expectedUpgrade, "PRNG IPv4");

    // Spoofed hostname sharing private prefix must always upgrade.
    std::string spoof = "http://" + std::to_string(a) + "." + std::to_string(b) + "evil.com/path";
    assertUpgradeExpectation(spoof, true, "PRNG spoofed prefix");

    // Random tracker domain + random subdomain vs random PSL pageHost.
    std::string tracker(kExpectedTrackerDomains[static_cast<size_t>(
        prng.nextInt(0, static_cast<int64_t>(kExpectedTrackerDomains.size() - 1)))]);
    std::string psl(kMultiLabelPsls[static_cast<size_t>(
        prng.nextInt(0, static_cast<int64_t>(kMultiLabelPsls.size() - 1)))]);
    std::string label = prng.nextASCII(2, 8, "abcdefghijklmnopqrstuvwxyz0123456789");
    std::string subTracker = label + "." + tracker;
    std::string pageHost = "site-" + label + "." + psl;

    PTK_ASSERT(safarium::IsTrackerOrAdHost(subTracker, pageHost),
               "PRNG tracker must be blocked on distinct PSL pageHost: " + subTracker + " on " + pageHost);
    PTK_ASSERT(!safarium::IsTrackerOrAdHost(subTracker, "www." + tracker),
               "PRNG same-site tracker must not be blocked: " + subTracker);
}

}  // namespace

PTK_INVARIANT_PROOF(
    "INV-021",
    "TrackerBlocker domain boundary, multi-label PSL isolation, and strict RFC1918 IPv4 filtering",
    verifyRandomizedTrial
)
