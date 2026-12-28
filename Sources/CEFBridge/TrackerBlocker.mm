#include "TrackerBlocker.h"

#include <algorithm>
#include <cctype>
#include <unordered_set>

namespace safarium {
namespace {

const std::unordered_set<std::string>& TrackerDomainSet() {
    static const std::unordered_set<std::string> kDomains = {
        // Google Ads & Analytics
        "doubleclick.net",
        "googlesyndication.com",
        "googleadservices.com",
        "google-analytics.com",
        "googletagmanager.com",
        "googletagservices.com",
        "adservice.google.com",
        "pagead2.googlesyndication.com",
        "tpc.googlesyndication.com",
        "fundingchoicesmessages.google.com",
        // Meta / Facebook / Instagram tracking
        "connect.facebook.net",
        "pixel.facebook.com",
        "an.facebook.com",
        "graph.facebook.com",
        // Microsoft / Bing / Clarity
        "bat.bing.com",
        "clarity.ms",
        "c.bing.com",
        "ads.msn.com",
        "adnxs.com",
        // Amazon Ads
        "amazon-adsystem.com",
        "aax.amazon-adsystem.com",
        "fls-na.amazon.com",
        // Programmatic Ad Networks & Exchanges
        "criteo.com",
        "criteo.net",
        "taboola.com",
        "outbrain.com",
        "pubmatic.com",
        "rubiconproject.com",
        "openx.net",
        "casalemedia.com",
        "indexww.com",
        "smartadserver.com",
        "advertising.com",
        "adroll.com",
        "adsrvr.org",
        "adform.net",
        "media.net",
        "mgid.com",
        "revcontent.com",
        "sharethrough.com",
        "triplelift.com",
        "33across.com",
        "bidswitch.net",
        "rlcdn.com",
        "bluekai.com",
        "krxd.net",
        "exelator.com",
        "demdex.net",
        "omtrdc.net",
        "everesttech.net",
        "mathtag.com",
        "turn.com",
        "serving-sys.com",
        "sizmek.com",
        "moatads.com",
        "doubleverify.com",
        "adsafeprotected.com",
        "yieldmo.com",
        "teads.tv",
        "spotxchange.com",
        "lijit.com",
        "sovrn.com",
        "gumgum.com",
        "zemanta.com",
        "contextweb.com",
        "pulsepoint.com",
        "undertone.com",
        "tremorhub.com",
        "stickyadstv.com",
        "vidible.tv",
        // Analytics, Telemetry & Session Replay
        "scorecardresearch.com",
        "quantserve.com",
        "hotjar.com",
        "hotjar.io",
        "fullstory.com",
        "mixpanel.com",
        "segment.io",
        "segment.com",
        "amplitude.com",
        "heapanalytics.com",
        "kissmetrics.com",
        "crazyegg.com",
        "mouseflow.com",
        "inspectlet.com",
        "logrocket.io",
        "pendo.io",
        "chartbeat.com",
        "chartbeat.net",
        "newrelic.com",
        "nr-data.net",
        "bam.nr-data.net",
        "optimizely.com",
        "vwo.com",
        "branch.io",
        "app.link",
        "appsflyer.com",
        "adjust.com",
        "kochava.com",
        "singular.net",
        "mparticle.com",
        "braze.com",
        "onesignal.com",
        "intercom.io",
        "drift.com",
        "hubspot.com",
        "hs-analytics.net",
        "hs-scripts.com",
        "hsadspixel.net",
        "marketo.net",
        "mktoresp.com",
        "pardot.com",
        "salesforceiq.com",
        // Social Pixels
        "ads-twitter.com",
        "analytics.twitter.com",
        "static.ads-twitter.com",
        "snap.licdn.com",
        "px.ads.linkedin.com",
        "ct.pinterest.com",
        "analytics.tiktok.com",
        "ads.tiktok.com",
        "sc-static.net",
        "tr.snapchat.com",
        "alb.reddit.com",
        "events.redditmedia.com",
        // Chinese Ad & Tracker Networks
        "hm.baidu.com",
        "cpro.baidu.com",
        "pos.baidu.com",
        "eclick.baidu.com",
        "dup.baidustatic.com",
        "cnzz.com",
        "s.cnzz.net",
        "umeng.com",
        "alog.umeng.com",
        "gdt.qq.com",
        "e.qq.com",
        "beacon.qq.com",
        "pingjs.qq.com",
        "tanx.com",
        "mmstat.com",
        "gm.mmstat.com",
        "log.mmstat.com",
        "p.tanx.com",
        "acjs.aliyun.com",
        "adashx.m.taobao.com",
        "miaozhen.com",
        "admaster.com.cn",
        "irs01.com",
        "51.la",
        "js.users.51.la",
        // Misc Trackers
        "addthis.com",
        "sharethis.com",
        "outbrainimg.com",
        "taboolasyndication.com",
        "zemanta.com",
        "ipify.org",
        "fingerprintjs.com",
        "fpjs.io",
    };
    return kDomains;
}

bool IsSameRegistrableSite(const std::string& a, const std::string& b) {
    if (a.empty() || b.empty()) return false;
    if (a == b) return true;
    auto lastTwo = [](const std::string& h) -> std::string {
        auto lastDot = h.rfind('.');
        if (lastDot == std::string::npos || lastDot == 0) return h;
        auto prevDot = h.rfind('.', lastDot - 1);
        if (prevDot == std::string::npos) return h;
        return h.substr(prevDot + 1);
    };
    return lastTwo(a) == lastTwo(b);
}

bool IsLocalOrPrivateHost(const std::string& host) {
    if (host.empty()) return true;
    if (host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]") {
        return true;
    }
    if (host.size() > 6 && host.compare(host.size() - 6, 6, ".local") == 0) {
        return true;
    }
    if (host.rfind("10.", 0) == 0 || host.rfind("192.168.", 0) == 0) {
        return true;
    }
    if (host.rfind("172.", 0) == 0) {
        size_t dot = host.find('.', 4);
        if (dot != std::string::npos) {
            int octet = std::atoi(host.substr(4, dot - 4).c_str());
            if (octet >= 16 && octet <= 31) return true;
        }
    }
    return false;
}

}  // namespace

std::string ExtractHostLower(const std::string& url) {
    auto schemeEnd = url.find("://");
    if (schemeEnd == std::string::npos) return {};
    size_t hostStart = schemeEnd + 3;
    if (hostStart >= url.size()) return {};

    // Skip userinfo if present (user:pass@host)
    size_t slashPos = url.find_first_of("/?#", hostStart);
    size_t authorityEnd = (slashPos == std::string::npos) ? url.size() : slashPos;
    size_t atPos = url.find('@', hostStart);
    if (atPos != std::string::npos && atPos < authorityEnd) {
        hostStart = atPos + 1;
    }

    std::string host;
    if (hostStart < authorityEnd && url[hostStart] == '[') {
        size_t closeBracket = url.find(']', hostStart);
        if (closeBracket != std::string::npos && closeBracket < authorityEnd) {
            host = url.substr(hostStart, closeBracket - hostStart + 1);
        }
    } else {
        size_t colonPos = url.find(':', hostStart);
        size_t hostEnd = (colonPos != std::string::npos && colonPos < authorityEnd) ? colonPos : authorityEnd;
        host = url.substr(hostStart, hostEnd - hostStart);
    }

    std::transform(host.begin(), host.end(), host.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return host;
}

bool IsTrackerOrAdHost(const std::string& host, const std::string& pageHost) {
    if (host.empty()) return false;
    // Never block first-party requests matching the page's own site
    if (!pageHost.empty() && IsSameRegistrableSite(host, pageHost)) {
        return false;
    }

    const auto& domains = TrackerDomainSet();
    if (domains.find(host) != domains.end()) {
        return true;
    }

    // Walk parent domain labels (e.g. a.b.doubleclick.net -> b.doubleclick.net -> doubleclick.net)
    size_t pos = 0;
    while ((pos = host.find('.', pos)) != std::string::npos) {
        ++pos;
        if (pos >= host.size()) break;
        std::string suffix = host.substr(pos);
        if (domains.find(suffix) != domains.end()) {
            return true;
        }
    }
    return false;
}

bool ShouldUpgradeToHTTPS(const std::string& url, std::string& upgradedOut) {
    if (url.size() < 8) return false;
    // Case-insensitive prefix check for "http://"
    if ((url[0] == 'h' || url[0] == 'H') &&
        (url[1] == 't' || url[1] == 'T') &&
        (url[2] == 't' || url[2] == 'T') &&
        (url[3] == 'p' || url[3] == 'P') &&
        url[4] == ':' && url[5] == '/' && url[6] == '/') {
        std::string host = ExtractHostLower(url);
        if (IsLocalOrPrivateHost(host)) {
            return false;
        }
        upgradedOut = "https://" + url.substr(7);
        return true;
    }
    return false;
}

}  // namespace safarium
