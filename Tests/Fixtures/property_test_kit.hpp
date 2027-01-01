// property_test_kit.hpp
// Zero-dependency deterministic property-based testing, shrinking, and invariant
// verification header for Safarium C++/ObjC++ test shards (C++17+).

#ifndef SAFARIUM_PROPERTY_TEST_KIT_HPP_
#define SAFARIUM_PROPERTY_TEST_KIT_HPP_

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <fstream>
#include <functional>
#include <iomanip>
#include <iostream>
#include <optional>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_set>
#include <utility>
#include <vector>

namespace safarium::ptk {

// MARK: - Deterministic PRNGs (SplitMix64 & XorShift64*)

class SplitMix64 {
public:
    explicit SplitMix64(uint64_t seed) : state_(seed) {}

    uint64_t nextUInt64() {
        state_ += 0x9E3779B97F4A7C15ULL;
        uint64_t z = state_;
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
        return z ^ (z >> 31);
    }

    SplitMix64 fork() {
        return SplitMix64(nextUInt64() ^ 0xA0761D6478BD642FULL);
    }

    int64_t nextInt(int64_t lo, int64_t hi) {
        if (lo > hi) throw std::invalid_argument("nextInt: lo > hi");
        uint64_t span = static_cast<uint64_t>(hi) - static_cast<uint64_t>(lo);
        if (span == UINT64_MAX) {
            return static_cast<int64_t>(nextUInt64());
        }
        uint64_t bound = span + 1ULL;
        uint64_t threshold = (0ULL - bound) % bound;
        uint64_t r = 0;
        do {
            r = nextUInt64();
        } while (r < threshold);
        return static_cast<int64_t>(static_cast<uint64_t>(lo) + (r % bound));
    }

    double nextDouble(double lo = 0.0, double hi = 1.0) {
        double unit = static_cast<double>(nextUInt64() >> 11) * (1.0 / static_cast<double>(1ULL << 53));
        return lo + unit * (hi - lo);
    }

    bool nextBool(double probability = 0.5) {
        if (probability <= 0.0) return false;
        if (probability >= 1.0) return true;
        return nextDouble() < probability;
    }

    template <typename T>
    const T& pick(const std::vector<T>& items) {
        if (items.empty()) throw std::invalid_argument("pick: empty vector");
        auto idx = static_cast<size_t>(nextInt(0, static_cast<int64_t>(items.size() - 1)));
        return items[idx];
    }

    template <typename T>
    void shuffle(std::vector<T>& items) {
        if (items.size() < 2) return;
        for (size_t i = items.size() - 1; i > 0; --i) {
            auto j = static_cast<size_t>(nextInt(0, static_cast<int64_t>(i)));
            if (i != j) std::swap(items[i], items[j]);
        }
    }

    std::string nextASCII(
        size_t minLen = 0,
        size_t maxLen = 24,
        const std::string& alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
    ) {
        if (alphabet.empty()) return {};
        size_t hi = std::max(minLen, maxLen);
        auto len = static_cast<size_t>(nextInt(static_cast<int64_t>(minLen), static_cast<int64_t>(hi)));
        std::string out;
        out.reserve(len);
        for (size_t i = 0; i < len; ++i) {
            auto idx = static_cast<size_t>(nextInt(0, static_cast<int64_t>(alphabet.size() - 1)));
            out.push_back(alphabet[idx]);
        }
        return out;
    }

    std::string nextHostName(bool includeIPs = true, bool includeLocal = true) {
        static const std::vector<std::string> kLocal = {
            "localhost", "127.0.0.1", "[::1]", "printer.local", "nas.local"
        };
        static const std::vector<std::string> kTlds = {
            "com", "org", "net", "io", "dev", "com.cn", "co.uk", "co.jp"
        };
        if (includeLocal && nextBool(0.12)) {
            return pick(kLocal);
        }
        if (includeIPs && nextBool(0.15)) {
            std::ostringstream oss;
            oss << nextInt(1, 254) << "." << nextInt(0, 255) << "." << nextInt(0, 255) << "." << nextInt(1, 254);
            return oss.str();
        }
        int labels = static_cast<int>(nextInt(1, 3));
        std::string host;
        for (int i = 0; i < labels; ++i) {
            std::string lbl = nextASCII(2, 10, "abcdefghijklmnopqrstuvwxyz0123456789");
            host += lbl + ".";
        }
        host += pick(kTlds);
        return host;
    }

    std::string nextURLString(bool includeSpecial = true) {
        static const std::vector<std::string> kSpecial = {
            "",
            "about:blank",
            "http://localhost:8080/test",
            "http://127.0.0.1:3000/api",
            "http://192.168.1.10/admin",
            "http://172.16.0.5/status",
            "https://1.1.1.1/dns-query",
            "https://[2001:db8::1]/",
        };
        if (includeSpecial && nextBool(0.18)) {
            return pick(kSpecial);
        }
        std::string scheme = nextBool(0.6) ? "https" : "http";
        std::string url = scheme + "://" + nextHostName(true, false);
        int depth = static_cast<int>(nextInt(0, 3));
        for (int i = 0; i < depth; ++i) {
            url += "/" + nextASCII(1, 8, "abcdefghijklmnopqrstuvwxyz0123456789_-");
        }
        if (nextBool(0.25)) {
            url += "?q=" + nextASCII(1, 8, "abcdefghijklmnopqrstuvwxyz0123456789");
        }
        return url;
    }

private:
    uint64_t state_;
};

class XorShift64Star {
public:
    explicit XorShift64Star(uint64_t seed) {
        SplitMix64 sm(seed);
        uint64_t init = sm.nextUInt64();
        state_ = (init == 0) ? 0x9E3779B97F4A7C15ULL : init;
    }

    uint64_t nextUInt64() {
        state_ ^= state_ >> 12;
        state_ ^= state_ << 25;
        state_ ^= state_ >> 27;
        return state_ * 0x2545F4914F6CDD1DULL;
    }

private:
    uint64_t state_;
};

// MARK: - Shrinking Primitives

inline std::vector<int64_t> shrinkInt(int64_t value) {
    if (value == 0) return {};
    std::vector<int64_t> out;
    out.push_back(0);
    if (value < 0 && value != INT64_MIN) out.push_back(-value);
    int64_t cur = value / 2;
    while (cur != 0) {
        out.push_back(cur);
        cur /= 2;
    }
    if (value > 1) out.push_back(value - 1);
    if (value < -1) out.push_back(value + 1);
    std::unordered_set<int64_t> seen;
    std::vector<int64_t> dedup;
    for (int64_t c : out) {
        if (c != value && seen.insert(c).second) dedup.push_back(c);
    }
    return dedup;
}

inline std::vector<double> shrinkDouble(double value) {
    if (value == 0.0 || !std::isfinite(value)) return {};
    std::vector<double> out = {0.0};
    if (value < 0.0) out.push_back(-value);
    double r = std::round(value);
    if (r != value) out.push_back(r);
    double h = value / 2.0;
    if (std::abs(h) > 1e-9 && h != value) out.push_back(h);
    return out;
}

inline std::vector<std::string> shrinkString(const std::string& s) {
    if (s.empty()) return {};
    std::vector<std::string> out = {""};
    if (s.size() > 1) {
        size_t mid = s.size() / 2;
        out.push_back(s.substr(0, mid));
        out.push_back(s.substr(mid));
        for (size_t i = 0; i < std::min<size_t>(s.size(), 16); ++i) {
            std::string copy = s;
            copy.erase(i, 1);
            out.push_back(std::move(copy));
        }
    }
    std::unordered_set<std::string> seen;
    std::vector<std::string> dedup;
    for (auto& c : out) {
        if (c != s && seen.insert(c).second) dedup.push_back(std::move(c));
    }
    return dedup;
}

template <typename T>
std::vector<std::vector<T>> shrinkVector(
    const std::vector<T>& arr,
    const std::function<std::vector<T>(const T&)>& shrinkElem = nullptr
) {
    if (arr.empty()) return {};
    std::vector<std::vector<T>> out;
    out.emplace_back();
    if (arr.size() > 1) {
        size_t mid = arr.size() / 2;
        out.emplace_back(arr.begin(), arr.begin() + static_cast<ptrdiff_t>(mid));
        out.emplace_back(arr.begin() + static_cast<ptrdiff_t>(mid), arr.end());
        for (size_t i = 0; i < std::min<size_t>(arr.size(), 24); ++i) {
            auto copy = arr;
            copy.erase(copy.begin() + static_cast<ptrdiff_t>(i));
            out.push_back(std::move(copy));
        }
    }
    if (shrinkElem) {
        for (size_t i = 0; i < std::min<size_t>(arr.size(), 12); ++i) {
            auto cands = shrinkElem(arr[i]);
            for (size_t k = 0; k < std::min<size_t>(cands.size(), 4); ++k) {
                auto copy = arr;
                copy[i] = cands[k];
                out.push_back(std::move(copy));
            }
        }
    }
    return out;
}

// MARK: - Assertions & Results

class PropertyFailure : public std::runtime_error {
public:
    explicit PropertyFailure(const std::string& msg) : std::runtime_error(msg) {}
};

#define PTK_ASSERT(cond, msg)                                                  \
    do {                                                                       \
        if (!(cond)) {                                                         \
            std::ostringstream _ptk_oss;                                       \
            _ptk_oss << (msg) << " (" << __FILE__ << ":" << __LINE__ << ")";   \
            throw ::safarium::ptk::PropertyFailure(_ptk_oss.str());            \
        }                                                                      \
    } while (0)

#define PTK_FAIL(msg)                                                          \
    do {                                                                       \
        std::ostringstream _ptk_oss;                                           \
        _ptk_oss << (msg) << " (" << __FILE__ << ":" << __LINE__ << ")";       \
        throw ::safarium::ptk::PropertyFailure(_ptk_oss.str());                \
    } while (0)

enum class TestMode {
    Head,
    Prefix,
    Invariants
};

inline std::string modeToString(TestMode m) {
    switch (m) {
        case TestMode::Head: return "head";
        case TestMode::Prefix: return "prefix";
        case TestMode::Invariants: return "invariants";
    }
    return "head";
}

enum class InvariantKind {
    Proof,
    Counterexample
};

struct Config {
    uint64_t seed = 0x5AFA121020260001ULL;
    int trials = 100;
    TestMode mode = TestMode::Head;
    std::string filter;
    bool jsonOutput = false;
    std::string jsonOutPath;
    bool listOnly = false;
};

struct TestResult {
    std::string id;
    std::string bugId;
    std::string propId;
    std::string invId;
    std::string title;
    std::string mode;
    std::string status;  // PASS, FAIL, PROVEN, COUNTEREXAMPLE_VERIFIED, SKIP
    int trialsRun = 0;
    std::string seed;
    int shrinkSteps = 0;
    std::string counterexample;
    std::string message;
    double elapsedMs = 0.0;
    std::string commit;
    std::string language = "cpp";
};

inline std::string seedToHex(uint64_t seed) {
    std::ostringstream oss;
    oss << "0x" << std::hex << std::setw(16) << std::setfill('0') << seed;
    return oss.str();
}

inline uint64_t deriveSeed(uint64_t base, const std::string& tag) {
    uint64_t h = 0xCBF29CE484222325ULL ^ base;
    for (unsigned char b : tag) {
        h ^= static_cast<uint64_t>(b);
        h *= 0x100000001B3ULL;
    }
    return h;
}

inline std::string escapeJson(const std::string& s) {
    std::ostringstream oss;
    for (unsigned char c : s) {
        switch (c) {
            case '"': oss << "\\\""; break;
            case '\\': oss << "\\\\"; break;
            case '\b': oss << "\\b"; break;
            case '\f': oss << "\\f"; break;
            case '\n': oss << "\\n"; break;
            case '\r': oss << "\\r"; break;
            case '\t': oss << "\\t"; break;
            default:
                if (c < 0x20) {
                    oss << "\\u" << std::hex << std::setw(4) << std::setfill('0') << static_cast<int>(c) << std::dec;
                } else {
                    oss << static_cast<char>(c);
                }
        }
    }
    return oss.str();
}

inline std::string resultToJson(const TestResult& r) {
    std::ostringstream oss;
    oss << "  {\n"
        << "    \"id\": \"" << escapeJson(r.id) << "\",\n"
        << "    \"bug_id\": " << (r.bugId.empty() ? "null" : ("\"" + escapeJson(r.bugId) + "\"")) << ",\n"
        << "    \"prop_id\": " << (r.propId.empty() ? "null" : ("\"" + escapeJson(r.propId) + "\"")) << ",\n"
        << "    \"inv_id\": " << (r.invId.empty() ? "null" : ("\"" + escapeJson(r.invId) + "\"")) << ",\n"
        << "    \"title\": \"" << escapeJson(r.title) << "\",\n"
        << "    \"mode\": \"" << escapeJson(r.mode) << "\",\n"
        << "    \"status\": \"" << escapeJson(r.status) << "\",\n"
        << "    \"trials_run\": " << r.trialsRun << ",\n"
        << "    \"seed\": \"" << escapeJson(r.seed) << "\",\n"
        << "    \"shrink_steps\": " << r.shrinkSteps << ",\n"
        << "    \"counterexample\": " << (r.counterexample.empty() ? "null" : ("\"" + escapeJson(r.counterexample) + "\"")) << ",\n"
        << "    \"message\": \"" << escapeJson(r.message) << "\",\n"
        << "    \"elapsed_ms\": " << std::fixed << std::setprecision(3) << r.elapsedMs << ",\n"
        << "    \"commit\": " << (r.commit.empty() ? "null" : ("\"" + escapeJson(r.commit) + "\"")) << ",\n"
        << "    \"language\": \"" << escapeJson(r.language) << "\"\n"
        << "  }";
    return oss.str();
}

inline std::string formatResultLine(const TestResult& r) {
    std::ostringstream oss;
    if (!r.bugId.empty()) {
        if (!r.propId.empty()) oss << r.propId << "(" << r.bugId << ")";
        else oss << r.bugId;
    } else if (!r.invId.empty()) {
        oss << r.invId;
    } else {
        oss << r.id;
    }
    oss << ": " << r.status << " [" << r.mode << ", trials=" << r.trialsRun << ", seed=" << r.seed;
    if (r.shrinkSteps > 0) oss << ", shrinks=" << r.shrinkSteps;
    oss << ", " << std::fixed << std::setprecision(2) << r.elapsedMs << "ms]";
    if (!r.counterexample.empty()) oss << " counterexample=" << r.counterexample;
    if (!r.message.empty() && r.status != "PASS" && r.status != "PROVEN") oss << " -- " << r.message;
    return oss.str();
}

struct ForAllOutcome {
    bool passed = true;
    int trialsRun = 0;
    int shrinkSteps = 0;
    std::string counterexample;
    std::string message = "ok";
};

template <typename T, typename GenFn, typename PropFn, typename ShrinkFn = std::function<std::vector<T>(const T&)>, typename DescFn = std::function<std::string(const T&)>>
ForAllOutcome forAll(
    int trials,
    uint64_t seed,
    GenFn&& gen,
    PropFn&& prop,
    ShrinkFn shrink = nullptr,
    DescFn describe = nullptr,
    int maxShrinkSteps = 200
) {
    SplitMix64 prng(seed);
    int count = std::max(1, trials);
    auto descFn = [&](const T& v) -> std::string {
        if (describe) return describe(v);
        std::ostringstream oss;
        oss << "<value>";
        (void)v;
        return oss.str();
    };

    for (int trial = 0; trial < count; ++trial) {
        T sample = gen(prng, trial);
        try {
            prop(sample);
        } catch (const std::exception& ex) {
            T current = sample;
            std::string lastMsg = ex.what();
            int steps = 0;
            if (shrink) {
                bool improved = true;
                while (improved && steps < maxShrinkSteps) {
                    improved = false;
                    for (const T& cand : shrink(current)) {
                        if (steps >= maxShrinkSteps) break;
                        try {
                            prop(cand);
                        } catch (const std::exception& candEx) {
                            current = cand;
                            lastMsg = candEx.what();
                            ++steps;
                            improved = true;
                            break;
                        }
                    }
                }
            }
            return {false, trial + 1, steps, descFn(current), lastMsg};
        }
    }
    return {true, count, 0, "", "ok"};
}

// MARK: - Registry & CLI Runner

class Registry {
public:
    using TrialFn = std::function<void(SplitMix64&, int)>;
    using RawFn = std::function<TestResult(const Config&)>;
    using CounterexampleFn = std::function<std::string(SplitMix64&)>;

    struct PropertyEntry {
        std::string bugId;
        std::string propId;
        std::string title;
        std::string commit;
        std::optional<int> defaultTrials;
        RawFn headCheck;
        RawFn prefixCheck;
    };

    struct InvariantEntry {
        std::string invId;
        std::string title;
        InvariantKind kind = InvariantKind::Proof;
        RawFn check;
    };

    static Registry& instance() {
        static Registry inst;
        return inst;
    }

    static std::string defaultPropId(const std::string& bugId) {
        if (bugId.rfind("BUG-", 0) == 0) {
            return "P" + bugId.substr(4);
        }
        return bugId;
    }

    void registerPropertyHead(
        const std::string& bugId,
        const std::string& propId,
        const std::string& title,
        const std::string& commit,
        TrialFn headFn,
        std::optional<int> trials = std::nullopt
    ) {
        PropertyEntry& entry = findOrCreateProperty(bugId, propId, title, commit, trials);
        entry.headCheck = makeTrialRunner(bugId, entry.propId, title, commit, "head", false, std::move(headFn), trials);
    }

    void registerPropertyPrefix(
        const std::string& bugId,
        const std::string& propId,
        const std::string& title,
        const std::string& commit,
        TrialFn prefixFn,
        std::optional<int> trials = std::nullopt
    ) {
        PropertyEntry& entry = findOrCreateProperty(bugId, propId, title, commit, trials);
        entry.prefixCheck = makeTrialRunner(bugId, entry.propId, title, commit, "prefix", true, std::move(prefixFn), trials);
    }

    void registerProperty(
        const std::string& bugId,
        const std::string& propId,
        const std::string& title,
        const std::string& commit,
        TrialFn headFn,
        TrialFn prefixFn = nullptr,
        std::optional<int> trials = std::nullopt
    ) {
        if (headFn) registerPropertyHead(bugId, propId, title, commit, std::move(headFn), trials);
        if (prefixFn) registerPropertyPrefix(bugId, propId, title, commit, std::move(prefixFn), trials);
    }

    void registerPropertyRaw(
        const std::string& bugId,
        const std::string& propId,
        const std::string& title,
        const std::string& commit,
        RawFn headFn,
        RawFn prefixFn = nullptr
    ) {
        PropertyEntry& entry = findOrCreateProperty(bugId, propId, title, commit, std::nullopt);
        if (headFn) entry.headCheck = std::move(headFn);
        if (prefixFn) entry.prefixCheck = std::move(prefixFn);
    }

    void registerInvariantProof(
        const std::string& invId,
        const std::string& title,
        TrialFn verifyFn,
        std::optional<int> trials = std::nullopt
    ) {
        InvariantEntry entry;
        entry.invId = invId;
        entry.title = title;
        entry.kind = InvariantKind::Proof;
        entry.check = [invId, title, verifyFn = std::move(verifyFn), trials](const Config& cfg) -> TestResult {
            int n = trials.value_or(cfg.trials);
            uint64_t effSeed = deriveSeed(cfg.seed, invId + ":proof");
            SplitMix64 prng(effSeed);
            auto t0 = std::chrono::steady_clock::now();
            for (int t = 0; t < n; ++t) {
                try {
                    verifyFn(prng, t);
                } catch (const std::exception& ex) {
                    auto t1 = std::chrono::steady_clock::now();
                    double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
                    return {invId, "", "", invId, title, "proof", "FAIL", t + 1, seedToHex(effSeed), 0,
                            "trial=" + std::to_string(t), ex.what(), ms, "", "cpp"};
                }
            }
            auto t1 = std::chrono::steady_clock::now();
            double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
            return {invId, "", "", invId, title, "proof", "PROVEN", n, seedToHex(effSeed), 0,
                    "", "proven", ms, "", "cpp"};
        };
        invariants_.push_back(std::move(entry));
    }

    void registerInvariantCounterexample(
        const std::string& invId,
        const std::string& title,
        CounterexampleFn verifyFn
    ) {
        InvariantEntry entry;
        entry.invId = invId;
        entry.title = title;
        entry.kind = InvariantKind::Counterexample;
        entry.check = [invId, title, verifyFn = std::move(verifyFn)](const Config& cfg) -> TestResult {
            uint64_t effSeed = deriveSeed(cfg.seed, invId + ":counterexample");
            SplitMix64 prng(effSeed);
            auto t0 = std::chrono::steady_clock::now();
            try {
                std::string ce = verifyFn(prng);
                auto t1 = std::chrono::steady_clock::now();
                double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
                if (ce.empty()) {
                    return {invId, "", "", invId, title, "counterexample", "FAIL", 1, seedToHex(effSeed), 0,
                            "", "counterexample verifier returned empty witness", ms, "", "cpp"};
                }
                return {invId, "", "", invId, title, "counterexample", "COUNTEREXAMPLE_VERIFIED", 1, seedToHex(effSeed), 0,
                        ce, "counterexample verified", ms, "", "cpp"};
            } catch (const std::exception& ex) {
                auto t1 = std::chrono::steady_clock::now();
                double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
                return {invId, "", "", invId, title, "counterexample", "FAIL", 1, seedToHex(effSeed), 0,
                        "", std::string("failed to reproduce counterexample: ") + ex.what(), ms, "", "cpp"};
            }
        };
        invariants_.push_back(std::move(entry));
    }

    const std::vector<PropertyEntry>& properties() const { return properties_; }
    const std::vector<InvariantEntry>& invariants() const { return invariants_; }

private:
    Registry() = default;
    std::vector<PropertyEntry> properties_;
    std::vector<InvariantEntry> invariants_;

    PropertyEntry& findOrCreateProperty(
        const std::string& bugId,
        const std::string& propId,
        const std::string& title,
        const std::string& commit,
        std::optional<int> trials
    ) {
        std::string pid = propId.empty() ? defaultPropId(bugId) : propId;
        for (auto& e : properties_) {
            if (e.bugId == bugId) {
                if (e.title.empty()) e.title = title;
                if (e.commit.empty()) e.commit = commit;
                if (!e.defaultTrials.has_value()) e.defaultTrials = trials;
                return e;
            }
        }
        properties_.push_back({bugId, pid, title, commit, trials, nullptr, nullptr});
        return properties_.back();
    }

    static RawFn makeTrialRunner(
        std::string bugId,
        std::string propId,
        std::string title,
        std::string commit,
        std::string modeStr,
        bool isPrefix,
        TrialFn fn,
        std::optional<int> trials
    ) {
        return [bugId = std::move(bugId),
                propId = std::move(propId),
                title = std::move(title),
                commit = std::move(commit),
                modeStr = std::move(modeStr),
                isPrefix,
                fn = std::move(fn),
                trials](const Config& cfg) -> TestResult {
            int n = trials.value_or(cfg.trials);
            uint64_t effSeed = deriveSeed(cfg.seed, bugId + ":" + modeStr);
            SplitMix64 prng(effSeed);
            auto t0 = std::chrono::steady_clock::now();
            for (int t = 0; t < n; ++t) {
                try {
                    fn(prng, t);
                } catch (const std::exception& ex) {
                    auto t1 = std::chrono::steady_clock::now();
                    double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
                    return {bugId, bugId, propId, "", title, modeStr, "FAIL", t + 1, seedToHex(effSeed), 0,
                            "trial=" + std::to_string(t), ex.what(), ms, commit, "cpp"};
                }
            }
            auto t1 = std::chrono::steady_clock::now();
            double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
            return {bugId, bugId, propId, "", title, modeStr, "PASS", n, seedToHex(effSeed), 0,
                    "", isPrefix ? "pre-fix logic unexpectedly passed" : "ok", ms, commit, "cpp"};
        };
    }
};

inline bool containsInsensitive(const std::string& haystack, const std::string& needle) {
    if (needle.empty()) return true;
    auto toLow = [](unsigned char c) { return static_cast<char>(std::tolower(c)); };
    std::string h = haystack;
    std::string n = needle;
    std::transform(h.begin(), h.end(), h.begin(), toLow);
    std::transform(n.begin(), n.end(), n.begin(), toLow);
    return h.find(n) != std::string::npos;
}

inline Config parseArgs(int argc, char** argv) {
    Config cfg;
    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--seed" && i + 1 < argc) {
            std::string raw = argv[++i];
            try {
                if (raw.rfind("0x", 0) == 0 || raw.rfind("0X", 0) == 0) {
                    cfg.seed = std::stoull(raw.substr(2), nullptr, 16);
                } else {
                    cfg.seed = std::stoull(raw, nullptr, 10);
                }
            } catch (...) {}
        } else if (arg == "--trials" && i + 1 < argc) {
            try {
                cfg.trials = std::max(1, std::stoi(argv[++i]));
            } catch (...) {}
        } else if (arg == "--mode" && i + 1 < argc) {
            std::string m = argv[++i];
            if (m == "head") cfg.mode = TestMode::Head;
            else if (m == "prefix") cfg.mode = TestMode::Prefix;
            else if (m == "invariants") cfg.mode = TestMode::Invariants;
        } else if (arg == "--filter" && i + 1 < argc) {
            cfg.filter = argv[++i];
        } else if (arg == "--json") {
            cfg.jsonOutput = true;
        } else if (arg == "--json-out" && i + 1 < argc) {
            cfg.jsonOutPath = argv[++i];
        } else if (arg == "--list") {
            cfg.listOnly = true;
        }
    }
    return cfg;
}

inline int runMain(int argc, char** argv) {
    Config cfg = parseArgs(argc, argv);
    auto& reg = Registry::instance();

    auto matches = [&](const std::string& id, const std::string& alt, const std::string& title) {
        if (cfg.filter.empty()) return true;
        return containsInsensitive(id, cfg.filter) ||
               containsInsensitive(alt, cfg.filter) ||
               containsInsensitive(title, cfg.filter);
    };

    if (cfg.listOnly) {
        for (const auto& p : reg.properties()) {
            if (matches(p.bugId, p.propId, p.title)) {
                std::cout << "PROP " << p.bugId << " " << p.propId
                          << " prefix=" << (p.prefixCheck ? "true" : "false")
                          << " -- " << p.title << "\n";
            }
        }
        for (const auto& inv : reg.invariants()) {
            if (matches(inv.invId, inv.kind == InvariantKind::Proof ? "proof" : "counterexample", inv.title)) {
                std::cout << "INV " << inv.invId << " "
                          << (inv.kind == InvariantKind::Proof ? "proof" : "counterexample")
                          << " -- " << inv.title << "\n";
            }
        }
        return 0;
    }

    std::vector<TestResult> results;
    int exitCode = 0;

    if (cfg.mode == TestMode::Head) {
        for (const auto& p : reg.properties()) {
            if (!matches(p.bugId, p.propId, p.title) || !p.headCheck) continue;
            TestResult res = p.headCheck(cfg);
            if (res.status == "FAIL") exitCode = 1;
            results.push_back(std::move(res));
        }
    } else if (cfg.mode == TestMode::Prefix) {
        for (const auto& p : reg.properties()) {
            if (!matches(p.bugId, p.propId, p.title) || !p.prefixCheck) continue;
            TestResult res = p.prefixCheck(cfg);
            if (res.status != "FAIL") exitCode = 1;
            results.push_back(std::move(res));
        }
    } else {
        for (const auto& inv : reg.invariants()) {
            std::string kindStr = (inv.kind == InvariantKind::Proof ? "proof" : "counterexample");
            if (!matches(inv.invId, kindStr, inv.title) || !inv.check) continue;
            TestResult res = inv.check(cfg);
            if (inv.kind == InvariantKind::Proof) {
                if (res.status != "PROVEN" && res.status != "PASS") exitCode = 1;
            } else {
                if (res.status != "COUNTEREXAMPLE_VERIFIED") exitCode = 1;
            }
            results.push_back(std::move(res));
        }
    }

    std::ostringstream jsonStream;
    jsonStream << "[\n";
    for (size_t i = 0; i < results.size(); ++i) {
        jsonStream << resultToJson(results[i]);
        if (i + 1 < results.size()) jsonStream << ",";
        jsonStream << "\n";
    }
    jsonStream << "]\n";

    if (!cfg.jsonOutPath.empty()) {
        std::ofstream ofs(cfg.jsonOutPath);
        if (ofs) ofs << jsonStream.str();
    }

    if (cfg.jsonOutput) {
        std::cout << jsonStream.str();
    } else {
        for (const auto& r : results) {
            std::cout << formatResultLine(r) << "\n";
        }
    }

    return exitCode;
}

namespace detail {
struct AutoRegistrar {
    template <typename Fn>
    explicit AutoRegistrar(Fn&& fn) {
        fn();
    }
};
}  // namespace detail

}  // namespace safarium::ptk

#define PTK_CONCAT_INNER(a, b) a##b
#define PTK_CONCAT(a, b) PTK_CONCAT_INNER(a, b)

#define PTK_PROPERTY_HEAD(bug_id, prop_id, title, commit, fn)                  \
    namespace {                                                                \
    static ::safarium::ptk::detail::AutoRegistrar                              \
        PTK_CONCAT(_ptk_head_reg_, __COUNTER__)([]() {                         \
            ::safarium::ptk::Registry::instance().registerPropertyHead(        \
                (bug_id), (prop_id), (title), (commit), (fn));                 \
        });                                                                    \
    }

#define PTK_PROPERTY_PREFIX(bug_id, prop_id, title, commit, fn)                \
    namespace {                                                                \
    static ::safarium::ptk::detail::AutoRegistrar                              \
        PTK_CONCAT(_ptk_prefix_reg_, __COUNTER__)([]() {                       \
            ::safarium::ptk::Registry::instance().registerPropertyPrefix(      \
                (bug_id), (prop_id), (title), (commit), (fn));                 \
        });                                                                    \
    }

#define PTK_INVARIANT_PROOF(inv_id, title, fn)                                 \
    namespace {                                                                \
    static ::safarium::ptk::detail::AutoRegistrar                              \
        PTK_CONCAT(_ptk_inv_proof_, __COUNTER__)([]() {                        \
            ::safarium::ptk::Registry::instance().registerInvariantProof(      \
                (inv_id), (title), (fn));                                      \
        });                                                                    \
    }

#define PTK_INVARIANT_COUNTEREXAMPLE(inv_id, title, fn)                        \
    namespace {                                                                \
    static ::safarium::ptk::detail::AutoRegistrar                              \
        PTK_CONCAT(_ptk_inv_ce_, __COUNTER__)([]() {                           \
            ::safarium::ptk::Registry::instance().registerInvariantCounterexample( \
                (inv_id), (title), (fn));                                      \
        });                                                                    \
    }

#define PTK_MAIN()                                                             \
    int main(int argc, char** argv) {                                          \
        return ::safarium::ptk::runMain(argc, argv);                           \
    }

#endif  // SAFARIUM_PROPERTY_TEST_KIT_HPP_
