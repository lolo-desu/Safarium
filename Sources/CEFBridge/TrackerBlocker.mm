#include "TrackerBlocker.h"
#include <array>
#include <cstdint>
#include <string_view>
#include <utility>
namespace safarium {
namespace {
constexpr char AsciiLower(char c) noexcept { return static_cast<char>(c + ((c >= 'A' && c <= 'Z') << 5)); }
constexpr uint64_t AsciiLower4(const char* p) noexcept {
    return static_cast<uint64_t>(static_cast<unsigned char>(AsciiLower(p[0]))) | (static_cast<uint64_t>(static_cast<unsigned char>(AsciiLower(p[1]))) << 8) |
           (static_cast<uint64_t>(static_cast<unsigned char>(AsciiLower(p[2]))) << 16) | (static_cast<uint64_t>(static_cast<unsigned char>(AsciiLower(p[3]))) << 24);
}
constexpr bool AsciiEqualFold(std::string_view a, std::string_view b) noexcept {
    if (a.size() != b.size()) return false;
    for (size_t i = 0; i < a.size(); ++i) if (AsciiLower(a[i]) != AsciiLower(b[i])) return false;
    return true;
}
constexpr bool AsciiEndsWithFold(std::string_view s, std::string_view suf) noexcept {
    return s.size() >= suf.size() && AsciiEqualFold(s.substr(s.size() - suf.size()), suf);
}
constexpr std::string_view kDomainsPacked =
    "33across.com 51.la aax.amazon-adsystem.com acjs.aliyun.com adashx.m.taobao.com addthis.com adform.net adjust.com admaster.com.cn adnxs.com adroll.com ads-twitter.com ads.msn.com ads.tiktok.com adsafeprotected.com adservice.google.com adsrvr.org advertising.com alb.reddit.com alog.umeng.com "
    "amazon-adsystem.com amplitude.com an.facebook.com analytics.tiktok.com analytics.twitter.com app.link appsflyer.com bam.nr-data.net bat.bing.com beacon.qq.com bidswitch.net bluekai.com branch.io braze.com c.bing.com casalemedia.com chartbeat.com chartbeat.net clarity.ms cnzz.com "
    "connect.facebook.net contextweb.com cpro.baidu.com crazyegg.com criteo.com criteo.net ct.pinterest.com demdex.net doubleclick.net doubleverify.com drift.com dup.baidustatic.com e.qq.com eclick.baidu.com events.redditmedia.com everesttech.net exelator.com fingerprintjs.com fls-na.amazon.com fpjs.io "
    "fullstory.com fundingchoicesmessages.google.com gdt.qq.com gm.mmstat.com google-analytics.com googleadservices.com googlesyndication.com googletagmanager.com googletagservices.com graph.facebook.com gumgum.com heapanalytics.com hm.baidu.com hotjar.com hotjar.io hs-analytics.net hs-scripts.com hsadspixel.net hubspot.com indexww.com "
    "inspectlet.com intercom.io ipify.org irs01.com js.users.51.la kissmetrics.com kochava.com krxd.net lijit.com log.mmstat.com logrocket.io marketo.net mathtag.com media.net mgid.com miaozhen.com mixpanel.com mktoresp.com mmstat.com moatads.com "
    "mouseflow.com mparticle.com newrelic.com nr-data.net omtrdc.net onesignal.com openx.net optimizely.com outbrain.com outbrainimg.com p.tanx.com pagead2.googlesyndication.com pardot.com pendo.io pingjs.qq.com pixel.facebook.com pos.baidu.com pubmatic.com pulsepoint.com px.ads.linkedin.com "
    "quantserve.com revcontent.com rlcdn.com rubiconproject.com s.cnzz.net salesforceiq.com sc-static.net scorecardresearch.com segment.com segment.io serving-sys.com sharethis.com sharethrough.com singular.net sizmek.com smartadserver.com snap.licdn.com sovrn.com spotxchange.com static.ads-twitter.com "
    "stickyadstv.com taboola.com taboolasyndication.com tanx.com teads.tv tpc.googlesyndication.com tr.snapchat.com tremorhub.com triplelift.com turn.com umeng.com undertone.com vidible.tv vwo.com yieldmo.com zemanta.com";
constexpr std::string_view kPslPacked =
    "ac.cn ac.in ac.jp ac.kr ac.nz ac.uk ac.za ad.jp bj.cn co.at co.id co.il co.in co.jp co.ke co.kr co.nz co.th co.uk co.za com.ar com.au com.br com.cn com.eg com.es com.hk com.mx com.my com.ng com.ph com.pk "
    "com.pl com.ru com.sa com.sg com.tr com.tw com.ua com.vn ed.jp edu.au edu.br edu.cn edu.hk edu.tw edu.uk eu.org firm.in gen.in go.jp go.kr gov.au gov.br gov.cn gov.hk gov.in gov.tw gov.uk gr.jp idv.hk idv.tw "
    "ind.in ltd.uk me.uk ne.jp ne.kr net.au net.br net.cn net.hk net.in net.nz net.tw net.uk or.jp or.kr org.au org.br org.cn org.hk org.il org.in org.nz org.tw org.uk org.za pe.kr plc.uk re.kr sh.cn";
struct HashSlot { uint64_t hash = 0; std::string_view domain{}; };
constexpr uint64_t QuickHash(std::string_view s) noexcept {
    size_t n = s.size();
    uint64_t h = (AsciiLower4(s.data()) << 32) | AsciiLower4(s.data() + n - 4);
    h ^= (static_cast<uint64_t>(static_cast<unsigned char>(AsciiLower(s[n >> 1]))) << 16) ^ (n * 0x9e3779b97f4a7c15ULL);
    h ^= h >> 30; h *= 0xbf58476d1ce4e5b9ULL; h ^= h >> 27;
    return h ? h : 1ULL;
}
template <size_t N>
constexpr std::pair<std::array<HashSlot, N>, size_t> BuildTable(std::string_view packed) noexcept {
    std::pair<std::array<HashSlot, N>, size_t> res{{}, 0};
    for (size_t p = 0; p < packed.size();) {
        size_t q = packed.find(' ', p);
        if (q == std::string_view::npos) q = packed.size();
        std::string_view d = packed.substr(p, q - p);
        uint64_t h = QuickHash(d);
        size_t i = static_cast<size_t>(h) & (N - 1);
        while (!res.first[i].domain.empty()) i = (i + 1u) & (N - 1);
        res.first[i] = {h, d}; ++res.second; p = q + 1;
    }
    return res;
}
constexpr auto kTrackerBuilt = BuildTable<512>(kDomainsPacked);
constexpr const auto& kTrackerTable = kTrackerBuilt.first;
constexpr auto kPslTable = BuildTable<256>(kPslPacked).first;
template <size_t N>
bool TableContainsFold(const std::array<HashSlot, N>& t, std::string_view s) noexcept {
    if (s.size() < 5) return false;
    uint64_t key = QuickHash(s);
    for (size_t i = static_cast<size_t>(key) & (N - 1); t[i].hash != 0; i = (i + 1u) & (N - 1))
        if (t[i].hash == key && AsciiEqualFold(t[i].domain, s)) return true;
    return false;
}
std::string_view RegistrableDomain(std::string_view h) noexcept {
    if (!h.empty() && h.back() == '.') h.remove_suffix(1);
    size_t d1 = h.rfind('.');
    if (d1 == std::string_view::npos || d1 == 0) return h;
    size_t d2 = h.rfind('.', d1 - 1);
    if (d2 == std::string_view::npos) return h;
    if ((h.size() - d1 == 3 || AsciiEqualFold(h.substr(d1 + 1), "org")) && TableContainsFold(kPslTable, h.substr(d2 + 1))) {
        size_t d3 = (d2 > 0) ? h.rfind('.', d2 - 1) : std::string_view::npos;
        return (d3 == std::string_view::npos) ? h : h.substr(d3 + 1);
    }
    return h.substr(d2 + 1);
}
bool IsSameRegistrableSite(std::string_view a, std::string_view b) noexcept {
    if (!a.empty() && a.back() == '.') a.remove_suffix(1);
    if (!b.empty() && b.back() == '.') b.remove_suffix(1);
    return !a.empty() && !b.empty() && (AsciiEqualFold(a, b) || AsciiEqualFold(RegistrableDomain(a), RegistrableDomain(b)));
}
bool ParseIPv4(std::string_view h, int (&oct)[4]) noexcept {
    size_t i = 0, n = h.size();
    for (int k = 0; k < 4; ++k) {
        if (k > 0 && (i >= n || h[i++] != '.')) return false;
        if (i >= n || h[i] < '0' || h[i] > '9') return false;
        int val = 0, digits = 0;
        while (i < n && h[i] >= '0' && h[i] <= '9') { val = val * 10 + (h[i++] - '0'); if (++digits > 3 || val > 255) return false; }
        oct[k] = val;
    }
    return i == n;
}
bool IsLocalOrPrivateHost(std::string_view host) noexcept {
    if (!host.empty() && host.back() == '.') host.remove_suffix(1);
    if (host.empty() || AsciiEqualFold(host, "localhost") || host == "::1" || host == "[::1]") return true;
    if ((AsciiEndsWithFold(host, ".localhost") && host.size() > 10) || (AsciiEndsWithFold(host, ".local") && host.size() > 6)) return true;
    int o[4]{};
    return ParseIPv4(host, o) && (o[0] == 127 || o[0] == 10 || (o[0] == 0 && o[1] == 0 && o[2] == 0 && o[3] == 0) || (o[0] == 192 && o[1] == 168) || (o[0] == 172 && o[1] >= 16 && o[1] <= 31));
}
std::string_view ExtractHostView(std::string_view url) noexcept {
    size_t s = url.find("://");
    if (s == std::string_view::npos || s + 3 >= url.size()) return {};
    size_t hs = s + 3, sl = url.find_first_of("/?#", hs), ae = (sl == std::string_view::npos) ? url.size() : sl;
    if (hs >= ae) return {};
    size_t at = url.rfind('@', ae - 1);
    if (at != std::string_view::npos && at >= hs) hs = at + 1;
    if (hs >= ae) return {};
    if (url[hs] == '[') {
        size_t cb = url.find(']', hs);
        return (cb != std::string_view::npos && cb < ae && (cb + 1 == ae || url[cb + 1] == ':')) ? url.substr(hs, cb - hs + 1) : std::string_view{};
    }
    size_t col = url.find(':', hs);
    return url.substr(hs, ((col != std::string_view::npos && col < ae) ? col : ae) - hs);
}
bool ContainsTrackerSuffix(std::string_view h) noexcept {
    if (!h.empty() && h.back() == '.') h.remove_suffix(1);
    if (h.empty() || h.front() == '.' || h.find("..") != std::string_view::npos) return false;
    for (size_t dot = h.rfind('.'); dot != std::string_view::npos && dot > 0;) {
        size_t prev = h.rfind('.', dot - 1);
        if (prev != std::string_view::npos && (prev == 0 || prev + 1 == dot || h[prev - 1] == '.')) return false;
        if (TableContainsFold(kTrackerTable, h.substr((prev == std::string_view::npos) ? 0 : prev + 1))) return true;
        if (prev == std::string_view::npos) break;
        dot = prev;
    }
    return false;
}
}  // namespace
std::string ExtractHostLower(const std::string& url) {
    std::string_view v = ExtractHostView(url);
    std::string out(v.data(), v.size());
    for (char& c : out) c = AsciiLower(c);
    return out;
}
bool IsTrackerOrAdHost(const std::string& host, const std::string& pageHost) {
    return !host.empty() && ContainsTrackerSuffix(host) && (pageHost.empty() || !IsSameRegistrableSite(host, pageHost));
}
bool ShouldUpgradeToHTTPS(const std::string& url, std::string& upgradedOut) {
    if (url.size() < 8 || !AsciiEqualFold(std::string_view(url).substr(0, 7), "http://")) return false;
    if (IsLocalOrPrivateHost(ExtractHostView(url))) return false;
    upgradedOut.assign("https://", 8); upgradedOut.append(url.data() + 7, url.size() - 7);
    return true;
}
size_t TrackerDomainCount() noexcept { return kTrackerBuilt.second; }
}  // namespace safarium