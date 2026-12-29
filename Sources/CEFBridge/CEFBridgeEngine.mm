#import "CEFBridge.h"
#import "TrackerBlocker.h"

#import <AppKit/AppKit.h>
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>

#include <atomic>
#include <cmath>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

#include "include/cef_app.h"
#include "include/cef_application_mac.h"
#include "include/cef_browser.h"
#include "include/cef_browser_process_handler.h"
#include "include/cef_client.h"
#include "include/cef_command_line.h"
#include "include/cef_context_menu_handler.h"
#include "include/cef_cookie.h"
#include "include/cef_devtools_message_observer.h"
#include "include/cef_display_handler.h"
#include "include/cef_download_handler.h"
#include "include/cef_find_handler.h"
#include "include/cef_focus_handler.h"
#include "include/cef_image.h"
#include "include/cef_jsdialog_handler.h"
#include "include/cef_keyboard_handler.h"
#include "include/cef_life_span_handler.h"
#include "include/cef_load_handler.h"
#include "include/cef_navigation_entry.h"
#include "include/cef_request_context.h"
#include "include/cef_request_handler.h"
#include "include/cef_resource_request_handler.h"
#include "include/cef_ssl_status.h"
#include "include/cef_task.h"
#include "include/cef_urlrequest.h"
#include "include/cef_version.h"
#include "include/cef_x509_certificate.h"
#include "include/internal/cef_time.h"
#include "include/wrapper/cef_closure_task.h"
#include "include/wrapper/cef_helpers.h"
#include "include/wrapper/cef_library_loader.h"

// MARK: - SafariumApplication (CefAppProtocol)

@interface SafariumApplication () <CefAppProtocol> {
    BOOL _handlingSendEvent;
}
@end

@implementation SafariumApplication

- (BOOL)isHandlingSendEvent {
    return _handlingSendEvent;
}

- (void)setHandlingSendEvent:(BOOL)handlingSendEvent {
    _handlingSendEvent = handlingSendEvent;
}

- (void)sendEvent:(NSEvent *)event {
    CefScopedSendingEvent sendingEventScoper;
    @try {
        [super sendEvent:event];
    } @catch (NSException *ex) {
        NSLog(@"[Safarium] Caught NSException in sendEvent: %@ (%@)", ex.name, ex.reason);
    }
}

@end

// Fallback conformance if NSApplication.shared was instantiated without SafariumApplication
static const void *kSafariumHandlingSendEventKey = &kSafariumHandlingSendEventKey;

@interface NSApplication (SafariumCefFallback) <CefAppProtocol>
@end

@implementation NSApplication (SafariumCefFallback)

- (BOOL)isHandlingSendEvent {
    NSNumber *n = objc_getAssociatedObject(self, kSafariumHandlingSendEventKey);
    return n ? [n boolValue] : NO;
}

- (void)setHandlingSendEvent:(BOOL)handlingSendEvent {
    objc_setAssociatedObject(self, kSafariumHandlingSendEventKey, @(handlingSendEvent), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

// MARK: - Helpers & Constants

namespace {

constexpr int kMenuIdOpenLinkNewTab = MENU_ID_USER_FIRST + 1;
constexpr int kMenuIdInspectElement = MENU_ID_USER_FIRST + 2;
constexpr int kMenuIdViewSource     = MENU_ID_USER_FIRST + 3;

NSString *ToNSString(const CefString &s) {
    if (s.empty()) return @"";
    std::string utf8 = s.ToString();
    NSString *ns = [[NSString alloc] initWithBytes:utf8.data()
                                            length:utf8.size()
                                          encoding:NSUTF8StringEncoding];
    return ns ?: @"";
}

CefString ToCefString(NSString * _Nullable s) {
    if (!s || s.length == 0) return CefString();
    const char *utf8 = [s UTF8String];
    return utf8 ? CefString(utf8) : CefString();
}

NSDate * _Nullable BaseTimeToNSDate(const CefBaseTime &bt) {
    if (bt.val == 0) return nil;
    cef_time_t ct = {};
    if (!cef_time_from_basetime(bt, &ct)) return nil;
    time_t t = 0;
    if (!cef_time_to_timet(&ct, &t)) return nil;
    return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)t];
}

double ZoomFactorToCefLevel(double factor) {
    double clamped = std::max(0.25, std::min(5.0, factor));
    return std::log(clamped) / std::log(1.2);
}

double CefLevelToZoomFactor(double level) {
    return std::pow(1.2, level);
}

const std::vector<double>& StandardZoomSteps() {
    static const std::vector<double> kSteps = {
        0.5, 0.75, 0.85, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0
    };
    return kSteps;
}

std::string OverlayScrollbarInjectJS(bool enabled) {
    if (!enabled) {
        return "(function(){var el=document.getElementById('__safarium_overlay_scrollbars__');if(el)el.remove();})();";
    }
    return
        "(function(){"
        "var id='__safarium_overlay_scrollbars__';"
        "var s=document.getElementById(id);"
        "if(!s){s=document.createElement('style');s.id=id;}"
        "s.textContent="
        "'html,body{scrollbar-width:auto !important;scrollbar-color:auto !important;}'"
        "'::-webkit-scrollbar{width:11px !important;height:11px !important;background:transparent !important;}'"
        "'::-webkit-scrollbar-track{background:transparent !important;}'"
        "'::-webkit-scrollbar-corner{background:transparent !important;}'"
        "'::-webkit-scrollbar-thumb{background-color:rgba(128,128,128,0.52) !important;border-radius:999px !important;border:2px solid transparent !important;background-clip:content-box !important;min-height:36px !important;}'"
        "'::-webkit-scrollbar-thumb:hover{background-color:rgba(128,128,128,0.78) !important;}'"
        "'@media(prefers-color-scheme:dark){'"
        "'::-webkit-scrollbar-thumb{background-color:rgba(160,160,160,0.48) !important;}'"
        "'::-webkit-scrollbar-thumb:hover{background-color:rgba(185,185,185,0.75) !important;}'"
        "'}';"
        "var target=document.head||document.documentElement;"
        "if(target&&s.parentNode!==target){target.appendChild(s);}"
        "})();";
}

bool ShouldForwardShortcutToApp(const CefKeyEvent &event, NSEvent *nsEvent) {
    // CRITICAL: Pressing modifier keys alone (Cmd/Shift/Option/Ctrl/CapsLock) delivers
    // NSEventTypeFlagsChanged. Calling -charactersIgnoringModifiers on non-key events
    // throws NSInternalInconsistencyException -> SIGILL crash!
    if (!nsEvent || (nsEvent.type != NSEventTypeKeyDown && nsEvent.type != NSEventTypeKeyUp)) {
        return false;
    }

    @try {
        bool cmd = (event.modifiers & EVENTFLAG_COMMAND_DOWN) != 0;
        bool ctrl = (event.modifiers & EVENTFLAG_CONTROL_DOWN) != 0;
        bool alt = (event.modifiers & EVENTFLAG_ALT_DOWN) != 0;
        bool shift = (event.modifiers & EVENTFLAG_SHIFT_DOWN) != 0;

        NSString *chars = [[nsEvent charactersIgnoringModifiers] lowercaseString];
        unichar ch = chars.length > 0 ? [chars characterAtIndex:0] : 0;

        // Ctrl+Tab / Ctrl+Shift+Tab -> switch tabs
        if (ctrl && !cmd && (ch == '\t' || event.native_key_code == 48)) {
            return true;
        }

        // F12 -> toggle Web Inspector / DevTools
        if (!cmd && !ctrl && !alt && event.native_key_code == 111) {
            return true;
        }

        if (!cmd) return false;

        // Keep text editing shortcuts inside web content!
        if (!alt && !ctrl && !shift) {
            if (ch == 'c' || ch == 'v' || ch == 'x' || ch == 'a' || ch == 'z') {
                return false;
            }
        }
        if (!alt && !ctrl && shift && ch == 'z') {
            return false;  // Redo inside page
        }

        // Standard Safari chrome shortcuts
        switch (ch) {
            case 't':  // Cmd+T new tab, Cmd+Shift+T reopen closed tab
            case 'w':  // Cmd+W close tab, Cmd+Shift+W close window
            case 'l':  // Cmd+L focus address bar, Cmd+Shift+L toggle sidebar
            case 'r':  // Cmd+R reload
            case 'f':  // Cmd+F find in page
            case 'g':  // Cmd+G find next, Cmd+Shift+G find previous
            case 'y':  // Cmd+Y show history
            case 'n':  // Cmd+N new window, Cmd+Shift+N private window
            case ',':  // Cmd+, settings
            case '[':  // Cmd+[ back, Cmd+Shift+[ prev tab
            case ']':  // Cmd+] forward, Cmd+Shift+] next tab
            case '{':  // Cmd+Shift+[
            case '}':  // Cmd+Shift+]
            case '+':  // Zoom in
            case '=':  // Zoom in
            case '-':  // Zoom out
            case '0':  // Reset zoom
            case '\\': // Shift+Cmd+\ tab overview
            case 'd':  // Cmd+D add bookmark
            case 'p':  // Cmd+P print
            case 'q':  // Cmd+Q quit
            case 'h':  // Cmd+H hide
            case 'm':  // Cmd+M minimize
                return true;
            default:
                break;
        }

        // Cmd+1..9 tab switching
        if (ch >= '1' && ch <= '9' && !alt && !ctrl) {
            return true;
        }

        // Option+Cmd+I (DevTools), Option+Cmd+U (View Source), Option+Cmd+L (Downloads), Option+Cmd+B (Bookmarks)
        if (alt && (ch == 'i' || ch == 'u' || ch == 'l' || ch == 'b' ||
                    event.native_key_code == 34 || event.native_key_code == 11)) {
            return true;
        }

        return false;
    } @catch (NSException *ex) {
        NSLog(@"[Safarium] Caught NSException in ShouldForwardShortcutToApp: %@", ex);
        return false;
    }
}

NSString *UniqueDownloadPath(NSString *directory, NSString *suggestedName) {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *safeName = [suggestedName lastPathComponent];
    if (!safeName || safeName.length == 0 || [safeName isEqualToString:@"/"] || [safeName isEqualToString:@"."]) {
        safeName = @"download";
    }

    NSString *base = [safeName stringByDeletingPathExtension];
    NSString *ext = [safeName pathExtension];
    NSString *candidate = [directory stringByAppendingPathComponent:safeName];

    int counter = 1;
    while ([fm fileExistsAtPath:candidate]) {
        NSString *numbered = ext.length > 0
            ? [NSString stringWithFormat:@"%@ (%d).%@", base, counter, ext]
            : [NSString stringWithFormat:@"%@ (%d)", base, counter];
        candidate = [directory stringByAppendingPathComponent:numbered];
        counter++;
    }
    return candidate;
}

}  // namespace

// MARK: - SafariumTabHostView

@interface SafariumTabHostView : NSView
@property (nonatomic, copy) NSString *tabId;
@property (nonatomic, weak, nullable) NSView *cefChildView;
- (void)syncChildFrame;
@end

@implementation SafariumTabHostView

- (instancetype)initWithFrame:(NSRect)frameRect tabId:(NSString *)tabId {
    self = [super initWithFrame:frameRect];
    if (self) {
        _tabId = [tabId copy];
        self.wantsLayer = YES;
        self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    }
    return self;
}

- (void)syncChildFrame {
    NSView *child = self.cefChildView;
    if (!child) return;
    if (child.superview != self) {
        [child removeFromSuperview];
        [self addSubview:child];
    }
    NSRect b = self.bounds;
    if (b.size.width > 0 && b.size.height > 0) {
        if (!NSEqualRects(child.frame, b)) {
            child.frame = b;
        }
        NSAutoresizingMaskOptions desiredMask = NSViewWidthSizable | NSViewHeightSizable;
        if (child.autoresizingMask != desiredMask) {
            child.autoresizingMask = desiredMask;
        }
    }
}

- (void)setFrameSize:(NSSize)newSize {
    NSSize cur = self.frame.size;
    if (std::fabs(cur.width - newSize.width) < 0.5 &&
        std::fabs(cur.height - newSize.height) < 0.5) {
        return;
    }
    [super setFrameSize:newSize];
    [self syncChildFrame];
}

- (void)layout {
    [super layout];
    [self syncChildFrame];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self syncChildFrame];
}

@end

// MARK: - Message Pump Helper

@interface SafariumMessagePump : NSObject
@property (nonatomic, strong, nullable) NSTimer *workTimer;
@property (nonatomic, strong, nullable) NSTimer *heartbeatTimer;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL pumping;
@property (nonatomic, assign) BOOL pendingWork;
- (void)start;
- (void)stop;
- (void)scheduleWorkAfterDelayMs:(int64_t)delayMs;
@end

@implementation SafariumMessagePump

- (void)start {
    self.active = YES;
    __weak SafariumMessagePump *weakSelf = self;
    self.heartbeatTimer = [NSTimer timerWithTimeInterval:0.016 repeats:YES block:^(NSTimer * _Nonnull timer) {
        SafariumMessagePump *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.active) return;
        [strongSelf doWorkNow];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.heartbeatTimer forMode:NSRunLoopCommonModes];
}

- (void)stop {
    self.active = NO;
    [self.workTimer invalidate];
    self.workTimer = nil;
    [self.heartbeatTimer invalidate];
    self.heartbeatTimer = nil;
}

- (void)scheduleWorkAfterDelayMs:(int64_t)delayMs {
    if (!self.active) return;
    int64_t clampedMs = delayMs;
    if (clampedMs < 0) clampedMs = 0;
    if (clampedMs > 33) clampedMs = 33;

    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.active) return;
        if (clampedMs == 0) {
            [self doWorkNow];
            return;
        }
        [self.workTimer invalidate];
        NSTimeInterval interval = (NSTimeInterval)clampedMs / 1000.0;
        __weak SafariumMessagePump *weakSelf = self;
        self.workTimer = [NSTimer timerWithTimeInterval:interval repeats:NO block:^(NSTimer * _Nonnull timer) {
            [weakSelf doWorkNow];
        }];
        [[NSRunLoop mainRunLoop] addTimer:self.workTimer forMode:NSRunLoopCommonModes];
    });
}

- (void)doWorkNow {
    if (!self.active) return;
    if (self.pumping) {
        self.pendingWork = YES;
        return;
    }
    self.pumping = YES;
    @try {
        CefDoMessageLoopWork();
    } @catch (NSException *ex) {
        NSLog(@"[Safarium] Caught NSException in CefDoMessageLoopWork: %@ (%@)", ex.name, ex.reason);
    }
    self.pumping = NO;

    if (self.pendingWork && self.active) {
        self.pendingWork = NO;
        [self scheduleWorkAfterDelayMs:0];
    }
}

@end

// MARK: - Forward Declarations & Shared Runtime Settings

struct RuntimeSettings {
    std::mutex mutex;
    std::string userAgent;
    std::string downloadsPath;
    std::vector<std::string> extensionDirs;
    bool overlayScrollbars = true;
    bool trackerBlocking = true;
    bool httpsOnly = false;
    bool smoothScrolling = true;
    bool hardwareGPU = true;
    CEFBridgeColorScheme colorScheme = CEFBridgeColorSchemeSystem;
};

struct TabRecord {
    std::string tabId;
    SafariumTabHostView *hostView = nil;
    CefRefPtr<CefBrowser> browser;
    NSWindow *devToolsWindow = nil;
    std::string pendingURL;
    bool isPrivate = false;
    bool isHidden = false;
    bool isClosing = false;
    bool isLoading = false;
    bool canGoBack = false;
    bool canGoForward = false;
    bool isAudioPlaying = false;
    bool isMuted = false;
    double loadingProgress = 0.0;
    double zoomFactor = 1.0;
    std::string url;
    std::string title;
    std::string faviconURL;
};

class SafariumCefApp;
class SafariumCefClient;

@interface CEFBridgeEngine () {
@public
    std::unique_ptr<CefScopedLibraryLoader> _libraryLoader;
    bool _loadedManually;
    CefRefPtr<SafariumCefApp> _cefApp;
    CefRefPtr<SafariumCefClient> _cefClient;
    CefRefPtr<CefRequestContext> _privateContext;
    SafariumMessagePump *_messagePump;
    RuntimeSettings _settings;

    std::unordered_map<std::string, std::shared_ptr<TabRecord>> _tabsById;
    std::mutex _browserMapMutex;
    std::unordered_map<int, std::string> _tabIdByBrowserId;
    std::unordered_map<int, std::string> _pageHostByBrowserId;
    std::unordered_map<int, CefRefPtr<CefDownloadItemCallback>> _activeDownloads;
}
@property (nonatomic, assign, readwrite) BOOL isInitialized;
@property (nonatomic, copy, readwrite) NSString *cefVersion;
@property (nonatomic, copy, readwrite) NSString *chromiumVersion;
@property (nonatomic, assign, readwrite) BOOL isGPUAccelerated;
@property (nonatomic, assign, readwrite) BOOL isSmoothScrollEnabled;
@property (nonatomic, assign, readwrite) BOOL isChromeRuntime;

- (std::shared_ptr<TabRecord>)tabRecordForBrowserId:(int)browserId;
- (std::string)tabIdForBrowserIdThreadSafe:(int)browserId;
- (std::string)pageHostForBrowserIdThreadSafe:(int)browserId;
- (void)emitNavigationStateForRecord:(const std::shared_ptr<TabRecord> &)rec;
- (void)openDevToolsWindowForRecord:(const std::shared_ptr<TabRecord> &)rec
                           inspectX:(NSInteger)x
                           inspectY:(NSInteger)y
                    hasInspectPoint:(BOOL)hasPoint;
@end

// MARK: - CEF Helper Callbacks

namespace {

class FaviconDownloadCallback : public CefDownloadImageCallback {
 public:
  FaviconDownloadCallback(CEFBridgeEngine *engine, std::string tabId)
      : engine_(engine), tabId_(std::move(tabId)) {}

  void OnDownloadImageFinished(const CefString &image_url,
                               int http_status_code,
                               CefRefPtr<CefImage> image) override {
      NSImage *nsImage = nil;
      if (image && !image->IsEmpty()) {
          int w = 0, h = 0;
          CefRefPtr<CefBinaryValue> png = image->GetAsPNG(1.0f, true, w, h);
          if (png && png->GetSize() > 0) {
              size_t sz = png->GetSize();
              NSMutableData *data = [NSMutableData dataWithLength:sz];
              png->GetData(data.mutableBytes, sz, 0);
              nsImage = [[NSImage alloc] initWithData:data];
          }
      }
      NSString *nsTabId = [NSString stringWithUTF8String:tabId_.c_str()];
      NSString *nsURL = ToNSString(image_url);
      CEFBridgeEngine *eng = engine_;
      dispatch_async(dispatch_get_main_queue(), ^{
          id<CEFBridgeDelegate> del = eng.delegate;
          if ([del respondsToSelector:@selector(cefBridge:didUpdateFavicon:url:forTab:)]) {
              [del cefBridge:eng didUpdateFavicon:nsImage url:nsURL forTab:nsTabId];
          }
      });
  }

 private:
  __weak CEFBridgeEngine *engine_;
  std::string tabId_;
  IMPLEMENT_REFCOUNTING(FaviconDownloadCallback);
};

class HistoryEntryCollector : public CefNavigationEntryVisitor {
 public:
  NSMutableArray<NSDictionary<NSString *, id> *> *entries = [NSMutableArray array];

  bool Visit(CefRefPtr<CefNavigationEntry> entry,
             bool current,
             int index,
             int total) override {
      if (!entry || !entry->IsValid()) return true;
      [entries addObject:@{
          @"index": @(index),
          @"title": ToNSString(entry->GetTitle()),
          @"url": ToNSString(entry->GetDisplayURL().empty() ? entry->GetURL() : entry->GetDisplayURL()),
          @"isCurrent": @(current)
      }];
      return true;
  }

 private:
  IMPLEMENT_REFCOUNTING(HistoryEntryCollector);
};

class ClearCompletionCallback : public CefCompletionCallback {
 public:
  explicit ClearCompletionCallback(dispatch_group_t group) : group_(group) {}
  void OnComplete() override {
      if (group_) dispatch_group_leave(group_);
  }

 private:
  dispatch_group_t group_;
  IMPLEMENT_REFCOUNTING(ClearCompletionCallback);
};

class DeleteCookiesDoneCallback : public CefDeleteCookiesCallback {
 public:
  explicit DeleteCookiesDoneCallback(dispatch_group_t group) : group_(group) {}
  void OnComplete(int num_deleted) override {
      if (group_) dispatch_group_leave(group_);
  }

 private:
  dispatch_group_t group_;
  IMPLEMENT_REFCOUNTING(DeleteCookiesDoneCallback);
};

class SimpleURLRequestClient : public CefURLRequestClient {
 public:
  explicit SimpleURLRequestClient(void (^completion)(NSData * _Nullable, NSInteger))
      : completion_([completion copy]) {}

  void OnRequestComplete(CefRefPtr<CefURLRequest> request) override {
      CEF_REQUIRE_UI_THREAD();
      NSData *resultData = nil;
      NSInteger statusCode = 0;
      if (request && request->GetResponse()) {
          statusCode = request->GetResponse()->GetStatus();
      }
      if (request && request->GetRequestStatus() == UR_SUCCESS && !buffer_.empty()) {
          resultData = [NSData dataWithBytes:buffer_.data() length:buffer_.size()];
      }
      auto cb = completion_;
      completion_ = nil;
      if (cb) {
          dispatch_async(dispatch_get_main_queue(), ^{
              cb(resultData, statusCode);
          });
      }
  }

  void OnUploadProgress(CefRefPtr<CefURLRequest> request, int64_t current, int64_t total) override {}
  void OnDownloadProgress(CefRefPtr<CefURLRequest> request, int64_t current, int64_t total) override {}

  void OnDownloadData(CefRefPtr<CefURLRequest> request, const void *data, size_t data_length) override {
      if (!data || data_length == 0) return;
      constexpr size_t kMaxBytes = 2 * 1024 * 1024;
      if (buffer_.size() < kMaxBytes) {
          size_t toCopy = std::min(data_length, kMaxBytes - buffer_.size());
          buffer_.append(static_cast<const char *>(data), toCopy);
      }
  }

  bool GetAuthCredentials(bool isProxy,
                          const CefString &host,
                          int port,
                          const CefString &realm,
                          const CefString &scheme,
                          CefRefPtr<CefAuthCallback> callback) override {
      return false;
  }

 private:
  std::string buffer_;
  void (^completion_)(NSData * _Nullable, NSInteger);
  IMPLEMENT_REFCOUNTING(SimpleURLRequestClient);
};

class SafariumDevToolsClient : public CefClient, public CefLifeSpanHandler {
 public:
  explicit SafariumDevToolsClient(NSRect targetAppKitRect)
      : target_rect_(targetAppKitRect) {}

  CefRefPtr<CefLifeSpanHandler> GetLifeSpanHandler() override { return this; }

  void OnAfterCreated(CefRefPtr<CefBrowser> browser) override {
      CEF_REQUIRE_UI_THREAD();
      NSRect rect = target_rect_;
      dispatch_async(dispatch_get_main_queue(), ^{
          if (!browser || !browser->GetHost()) return;
          NSView *view = (__bridge NSView *)browser->GetHost()->GetWindowHandle();
          NSWindow *win = view.window;
          if (win && rect.size.width > 0 && rect.size.height > 0) {
              [win setFrame:rect display:YES];
              const char *launchDisplay = getenv("SAFARIUM_LAUNCH_DISPLAY");
              if (launchDisplay && strcmp(launchDisplay, "secondary") == 0) {
                  [win orderFront:nil];
              }
          }
      });
  }

 private:
  NSRect target_rect_;
  IMPLEMENT_REFCOUNTING(SafariumDevToolsClient);
};

class SnapshotDevToolsObserver : public CefDevToolsMessageObserver {
 public:
  explicit SnapshotDevToolsObserver(void (^completion)(NSImage * _Nullable))
      : completion_([completion copy]) {}

  void Attach(int messageId, CefRefPtr<CefRegistration> reg) {
      expected_id_ = messageId;
      registration_ = reg;
      // Safety timeout so callback never hangs if tab closes mid-capture
      CefRefPtr<SnapshotDevToolsObserver> selfRef(this);
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                     dispatch_get_main_queue(), ^{
          selfRef->FinishWithImage(nil);
      });
  }

  void OnDevToolsMethodResult(CefRefPtr<CefBrowser> browser,
                              int message_id,
                              bool success,
                              const void *result,
                              size_t result_size) override {
      CEF_REQUIRE_UI_THREAD();
      if (message_id != expected_id_) return;

      NSImage *captured = nil;
      if (success && result && result_size > 0) {
          @try {
              NSData *jsonData = [NSData dataWithBytes:result length:result_size];
              NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
              NSString *b64 = [dict isKindOfClass:[NSDictionary class]] ? dict[@"data"] : nil;
              if ([b64 isKindOfClass:[NSString class]] && b64.length > 0) {
                  NSData *imgData = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
                  if (imgData.length > 0) {
                      captured = [[NSImage alloc] initWithData:imgData];
                  }
              }
          } @catch (NSException *ex) {
              NSLog(@"[Safarium] Snapshot decode exception: %@", ex);
          }
      }
      FinishWithImage(captured);
  }

  void OnDevToolsAgentDetached(CefRefPtr<CefBrowser> browser) override {
      CEF_REQUIRE_UI_THREAD();
      FinishWithImage(nil);
  }

 private:
  void FinishWithImage(NSImage * _Nullable image) {
      if (finished_) return;
      finished_ = true;
      auto cb = completion_;
      completion_ = nil;
      // Release registration on UI thread
      CefRefPtr<CefRegistration> reg = registration_;
      registration_ = nullptr;
      (void)reg;
      if (cb) {
          dispatch_async(dispatch_get_main_queue(), ^{
              cb(image);
          });
      }
  }

  int expected_id_ = 0;
  bool finished_ = false;
  CefRefPtr<CefRegistration> registration_;
  void (^completion_)(NSImage * _Nullable);
  IMPLEMENT_REFCOUNTING(SnapshotDevToolsObserver);
};

}  // namespace

// MARK: - SafariumCefApp

class SafariumCefApp : public CefApp, public CefBrowserProcessHandler {
 public:
  explicit SafariumCefApp(CEFBridgeEngine *engine) : engine_(engine) {}

  CefRefPtr<CefBrowserProcessHandler> GetBrowserProcessHandler() override {
      return this;
  }

  void OnBeforeCommandLineProcessing(const CefString &process_type,
                                     CefRefPtr<CefCommandLine> command_line) override {
      // Avoid macOS Keychain prompt for ad-hoc signed builds
      command_line->AppendSwitch("use-mock-keychain");
      command_line->AppendSwitchWithValue("password-store", "basic");
      command_line->AppendSwitch("enable-overlay-scrollbar");

      bool smooth = true;
      bool gpu = true;
      std::vector<std::string> extDirs;
      {
          std::lock_guard<std::mutex> lock(engine_->_settings.mutex);
          smooth = engine_->_settings.smoothScrolling;
          gpu = engine_->_settings.hardwareGPU;
          extDirs = engine_->_settings.extensionDirs;
      }

      if (smooth) {
          command_line->AppendSwitch("enable-smooth-scrolling");
      }
      if (gpu) {
          command_line->AppendSwitch("enable-gpu-rasterization");
          command_line->AppendSwitch("enable-zero-copy");
          command_line->AppendSwitch("ignore-gpu-blocklist");
      } else {
          command_line->AppendSwitch("disable-gpu");
      }

      // Load unpacked Chrome extensions if any valid directories were configured
      if (!extDirs.empty()) {
          std::string joined;
          NSFileManager *fm = [NSFileManager defaultManager];
          for (const auto &dir : extDirs) {
              NSString *nsDir = [NSString stringWithUTF8String:dir.c_str()];
              NSString *manifest = [nsDir stringByAppendingPathComponent:@"manifest.json"];
              if ([fm fileExistsAtPath:manifest]) {
                  if (!joined.empty()) joined += ",";
                  joined += dir;
              }
          }
          if (!joined.empty()) {
              command_line->AppendSwitchWithValue("load-extension", joined);
          }
      }
  }

  void OnContextInitialized() override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;

      // Apply initial color scheme to global request context
      CEFBridgeColorScheme scheme;
      {
          std::lock_guard<std::mutex> lock(eng->_settings.mutex);
          scheme = eng->_settings.colorScheme;
      }
      auto ctx = CefRequestContext::GetGlobalContext();
      if (ctx) {
          cef_color_variant_t variant = CEF_COLOR_VARIANT_SYSTEM;
          if (scheme == CEFBridgeColorSchemeLight) variant = CEF_COLOR_VARIANT_LIGHT;
          else if (scheme == CEFBridgeColorSchemeDark) variant = CEF_COLOR_VARIANT_DARK;
          ctx->SetChromeColorScheme(variant, 0);
      }

      dispatch_async(dispatch_get_main_queue(), ^{
          id<CEFBridgeDelegate> del = eng.delegate;
          if ([del respondsToSelector:@selector(cefBridgeDidFinishInitialSetup:)]) {
              [del cefBridgeDidFinishInitialSetup:eng];
          }
      });
  }

  void OnScheduleMessagePumpWork(int64_t delay_ms) override {
      CEFBridgeEngine *eng = engine_;
      if (eng && eng->_messagePump) {
          [eng->_messagePump scheduleWorkAfterDelayMs:delay_ms];
      }
  }

 private:
  __weak CEFBridgeEngine *engine_;
  IMPLEMENT_REFCOUNTING(SafariumCefApp);
};

// MARK: - SafariumCefClient

class SafariumCefClient : public CefClient,
                          public CefLifeSpanHandler,
                          public CefDisplayHandler,
                          public CefLoadHandler,
                          public CefRequestHandler,
                          public CefResourceRequestHandler,
                          public CefDownloadHandler,
                          public CefJSDialogHandler,
                          public CefFindHandler,
                          public CefFocusHandler,
                          public CefKeyboardHandler,
                          public CefContextMenuHandler {
 public:
  explicit SafariumCefClient(CEFBridgeEngine *engine) : engine_(engine) {}

  CefRefPtr<CefLifeSpanHandler> GetLifeSpanHandler() override { return this; }
  CefRefPtr<CefDisplayHandler> GetDisplayHandler() override { return this; }
  CefRefPtr<CefLoadHandler> GetLoadHandler() override { return this; }
  CefRefPtr<CefRequestHandler> GetRequestHandler() override { return this; }
  CefRefPtr<CefDownloadHandler> GetDownloadHandler() override { return this; }
  CefRefPtr<CefJSDialogHandler> GetJSDialogHandler() override { return this; }
  CefRefPtr<CefFindHandler> GetFindHandler() override { return this; }
  CefRefPtr<CefFocusHandler> GetFocusHandler() override { return this; }
  CefRefPtr<CefKeyboardHandler> GetKeyboardHandler() override { return this; }
  CefRefPtr<CefContextMenuHandler> GetContextMenuHandler() override { return this; }

  // --- CefLifeSpanHandler ---

  bool OnBeforePopup(CefRefPtr<CefBrowser> browser,
                     CefRefPtr<CefFrame> frame,
                     int popup_id,
                     const CefString &target_url,
                     const CefString &target_frame_name,
                     WindowOpenDisposition target_disposition,
                     bool user_gesture,
                     const CefPopupFeatures &popupFeatures,
                     CefWindowInfo &windowInfo,
                     CefRefPtr<CefClient> &client,
                     CefBrowserSettings &settings,
                     CefRefPtr<CefDictionaryValue> &extra_info,
                     bool *no_javascript_access) override {
      CEF_REQUIRE_UI_THREAD();
      std::string urlStr = target_url.ToString();
      if (urlStr.empty()) {
          urlStr = "about:blank";
      }

      CEFBridgePopupDisposition disp = CEFBridgePopupDispositionNewForegroundTab;
      if (target_disposition == CEF_WOD_NEW_BACKGROUND_TAB) {
          disp = CEFBridgePopupDispositionNewBackgroundTab;
      } else if (target_disposition == CEF_WOD_NEW_WINDOW || target_disposition == CEF_WOD_NEW_POPUP) {
          disp = CEFBridgePopupDispositionNewWindow;
      } else if (target_disposition == CEF_WOD_CURRENT_TAB) {
          disp = CEFBridgePopupDispositionCurrentTab;
      }

      CEFBridgeEngine *eng = engine_;
      std::string sourceTabId = eng ? [eng tabIdForBrowserIdThreadSafe:browser->GetIdentifier()] : "";
      NSString *nsURL = [NSString stringWithUTF8String:urlStr.c_str()] ?: @"about:blank";
      NSString *nsSource = sourceTabId.empty() ? nil : [NSString stringWithUTF8String:sourceTabId.c_str()];

      dispatch_async(dispatch_get_main_queue(), ^{
          id<CEFBridgeDelegate> del = eng.delegate;
          if ([del respondsToSelector:@selector(cefBridge:didRequestNewTabWithURL:disposition:fromTab:)]) {
              [del cefBridge:eng didRequestNewTabWithURL:nsURL disposition:disp fromTab:nsSource];
          }
      });
      return true;  // Cancel native popup; Safarium opens a proper tab
  }

  void OnAfterCreated(CefRefPtr<CefBrowser> browser) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;

      // Match this browser to the TabRecord whose hostView is its parent view
      NSView *cefView = (__bridge NSView *)browser->GetHost()->GetWindowHandle();
      std::shared_ptr<TabRecord> matched;
      for (auto &kv : eng->_tabsById) {
          auto &rec = kv.second;
          if (!rec->browser && rec->hostView && cefView &&
              (cefView.superview == rec->hostView || cefView == rec->hostView)) {
              matched = rec;
              break;
          }
      }
      // Fallback: pick first unbound TabRecord
      if (!matched) {
          for (auto &kv : eng->_tabsById) {
              if (!kv.second->browser) {
                  matched = kv.second;
                  break;
              }
          }
      }

      if (!matched) return;
      matched->browser = browser;
      {
          std::lock_guard<std::mutex> lock(eng->_browserMapMutex);
          eng->_tabIdByBrowserId[browser->GetIdentifier()] = matched->tabId;
      }

      if (cefView && matched->hostView) {
          matched->hostView.cefChildView = cefView;
          [matched->hostView syncChildFrame];
      }

      if (matched->isHidden) {
          browser->GetHost()->WasHidden(true);
      }
      if (matched->isMuted) {
          browser->GetHost()->SetAudioMuted(true);
      }
      if (std::abs(matched->zoomFactor - 1.0) > 0.001) {
          browser->GetHost()->SetZoomLevel(ZoomFactorToCefLevel(matched->zoomFactor));
      }
      if (!matched->pendingURL.empty()) {
          std::string u = matched->pendingURL;
          matched->pendingURL.clear();
          browser->GetMainFrame()->LoadURL(u);
      }
      [eng emitNavigationStateForRecord:matched];
  }

  bool DoClose(CefRefPtr<CefBrowser> browser) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      NSView *cefView = (__bridge NSView *)browser->GetHost()->GetWindowHandle();
      if (cefView && cefView.superview) {
          // Detach cefView from SafariBrowserWindow BEFORE returning false so CEF
          // NEVER sends performClose: to SafariBrowserWindow (preserving all other tabs).
          [cefView removeFromSuperview];
      }
      if (eng) {
          auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
          if (rec) {
              if (rec->hostView) {
                  rec->hostView.cefChildView = nil;
                  if (rec->hostView.superview) {
                      [rec->hostView removeFromSuperview];
                  }
              }
          }
      }
      return false;
  }

  void OnBeforeClose(CefRefPtr<CefBrowser> browser) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;

      int bid = browser->GetIdentifier();
      std::string tabId;
      {
          std::lock_guard<std::mutex> lock(eng->_browserMapMutex);
          auto it = eng->_tabIdByBrowserId.find(bid);
          if (it != eng->_tabIdByBrowserId.end()) {
              tabId = it->second;
              eng->_tabIdByBrowserId.erase(it);
          }
          eng->_pageHostByBrowserId.erase(bid);
      }

      if (!tabId.empty()) {
          auto it = eng->_tabsById.find(tabId);
          if (it != eng->_tabsById.end()) {
              auto rec = it->second;
              if (rec->devToolsWindow) {
                  [rec->devToolsWindow close];
                  rec->devToolsWindow = nil;
              }
              rec->browser = nullptr;
              bool wasExplicitClose = rec->isClosing;
              eng->_tabsById.erase(it);
              if (!wasExplicitClose) {
                  NSString *nsTabId = [NSString stringWithUTF8String:tabId.c_str()];
                  dispatch_async(dispatch_get_main_queue(), ^{
                      id<CEFBridgeDelegate> del = eng.delegate;
                      if ([del respondsToSelector:@selector(cefBridge:didCloseTab:)]) {
                          [del cefBridge:eng didCloseTab:nsTabId];
                      }
                  });
              }
          }
      }
  }

  // --- CefDisplayHandler ---

  void OnAddressChange(CefRefPtr<CefBrowser> browser,
                       CefRefPtr<CefFrame> frame,
                       const CefString &url) override {
      CEF_REQUIRE_UI_THREAD();
      if (!frame->IsMain()) return;
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return;

      rec->url = url.ToString();
      {
          std::lock_guard<std::mutex> lock(eng->_browserMapMutex);
          eng->_pageHostByBrowserId[browser->GetIdentifier()] = safarium::ExtractHostLower(rec->url);
      }
      [eng emitNavigationStateForRecord:rec];
  }

  void OnTitleChange(CefRefPtr<CefBrowser> browser, const CefString &title) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return;

      rec->title = title.ToString();
      [eng emitNavigationStateForRecord:rec];
  }

  void OnFaviconURLChange(CefRefPtr<CefBrowser> browser,
                          const std::vector<CefString> &icon_urls) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng || icon_urls.empty()) return;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return;

      rec->faviconURL = icon_urls[0].ToString();
      [eng emitNavigationStateForRecord:rec];

      browser->GetHost()->DownloadImage(
          icon_urls[0],
          true,
          64,
          false,
          new FaviconDownloadCallback(eng, rec->tabId));
  }

  void OnStatusMessage(CefRefPtr<CefBrowser> browser, const CefString &value) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return;

      NSString *nsTabId = [NSString stringWithUTF8String:rec->tabId.c_str()];
      NSString *nsVal = value.empty() ? nil : ToNSString(value);
      id<CEFBridgeDelegate> del = eng.delegate;
      if ([del respondsToSelector:@selector(cefBridge:didHoverURL:forTab:)]) {
          [del cefBridge:eng didHoverURL:nsVal forTab:nsTabId];
      }
  }

  void OnLoadingProgressChange(CefRefPtr<CefBrowser> browser, double progress) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return;

      rec->loadingProgress = std::max(0.0, std::min(1.0, progress));
      [eng emitNavigationStateForRecord:rec];
  }

  // --- CefLoadHandler ---

  void OnLoadingStateChange(CefRefPtr<CefBrowser> browser,
                            bool isLoading,
                            bool canGoBack,
                            bool canGoForward) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return;

      rec->isLoading = isLoading;
      rec->canGoBack = canGoBack;
      rec->canGoForward = canGoForward;
      if (!isLoading) {
          rec->loadingProgress = 1.0;
      }
      [eng emitNavigationStateForRecord:rec];
  }

  void OnLoadEnd(CefRefPtr<CefBrowser> browser,
                 CefRefPtr<CefFrame> frame,
                 int httpStatusCode) override {
      CEF_REQUIRE_UI_THREAD();
      if (!frame->IsMain()) return;
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;

      bool injectScrollbars = true;
      {
          std::lock_guard<std::mutex> lock(eng->_settings.mutex);
          injectScrollbars = eng->_settings.overlayScrollbars;
      }
      if (injectScrollbars) {
          frame->ExecuteJavaScript(OverlayScrollbarInjectJS(true), frame->GetURL(), 0);
      }

      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (rec) {
          [eng emitNavigationStateForRecord:rec];
      }
  }

  // --- CefRequestHandler & CefResourceRequestHandler ---

  bool OnOpenURLFromTab(CefRefPtr<CefBrowser> browser,
                        CefRefPtr<CefFrame> frame,
                        const CefString &target_url,
                        WindowOpenDisposition target_disposition,
                        bool user_gesture) override {
      CEF_REQUIRE_UI_THREAD();
      if (target_disposition == CEF_WOD_CURRENT_TAB) {
          return false;
      }

      CEFBridgePopupDisposition disp = CEFBridgePopupDispositionNewForegroundTab;
      if (target_disposition == CEF_WOD_NEW_BACKGROUND_TAB) {
          disp = CEFBridgePopupDispositionNewBackgroundTab;
      } else if (target_disposition == CEF_WOD_NEW_WINDOW || target_disposition == CEF_WOD_NEW_POPUP) {
          disp = CEFBridgePopupDispositionNewWindow;
      }

      CEFBridgeEngine *eng = engine_;
      std::string sourceTabId = eng ? [eng tabIdForBrowserIdThreadSafe:browser->GetIdentifier()] : "";
      NSString *nsURL = ToNSString(target_url);
      NSString *nsSource = sourceTabId.empty() ? nil : [NSString stringWithUTF8String:sourceTabId.c_str()];

      dispatch_async(dispatch_get_main_queue(), ^{
          id<CEFBridgeDelegate> del = eng.delegate;
          if ([del respondsToSelector:@selector(cefBridge:didRequestNewTabWithURL:disposition:fromTab:)]) {
              [del cefBridge:eng didRequestNewTabWithURL:nsURL disposition:disp fromTab:nsSource];
          }
      });
      return true;
  }

  CefRefPtr<CefResourceRequestHandler> GetResourceRequestHandler(
      CefRefPtr<CefBrowser> browser,
      CefRefPtr<CefFrame> frame,
      CefRefPtr<CefRequest> request,
      bool is_navigation,
      bool is_download,
      const CefString &request_initiator,
      bool &disable_default_handling) override {
      return this;
  }

  ReturnValue OnBeforeResourceLoad(CefRefPtr<CefBrowser> browser,
                                   CefRefPtr<CefFrame> frame,
                                   CefRefPtr<CefRequest> request,
                                   CefRefPtr<CefCallback> callback) override {
      CEFBridgeEngine *eng = engine_;
      if (!eng) return RV_CONTINUE;

      std::string ua;
      bool blockTrackers = false;
      bool httpsOnly = false;
      {
          std::lock_guard<std::mutex> lock(eng->_settings.mutex);
          ua = eng->_settings.userAgent;
          blockTrackers = eng->_settings.trackerBlocking;
          httpsOnly = eng->_settings.httpsOnly;
      }

      // 1. Custom User-Agent header override (works immediately without restart)
      if (!ua.empty()) {
          request->SetHeaderByName("User-Agent", ua, true);
      }

      std::string url = request->GetURL().ToString();
      auto resType = request->GetResourceType();

      // 2. HTTPS-Only upgrade on top-level document navigations
      if (httpsOnly && resType == RT_MAIN_FRAME) {
          std::string upgraded;
          if (safarium::ShouldUpgradeToHTTPS(url, upgraded)) {
              request->SetURL(upgraded);
              url = upgraded;
          }
      }

      // 3. Ad/Tracker blocking on subresources (never block main-frame navigation)
      if (blockTrackers && resType != RT_MAIN_FRAME && browser) {
          std::string reqHost = safarium::ExtractHostLower(url);
          std::string pageHost = [eng pageHostForBrowserIdThreadSafe:browser->GetIdentifier()];
          if (safarium::IsTrackerOrAdHost(reqHost, pageHost)) {
              std::string tabId = [eng tabIdForBrowserIdThreadSafe:browser->GetIdentifier()];
              if (!tabId.empty()) {
                  NSString *nsTabId = [NSString stringWithUTF8String:tabId.c_str()];
                  NSString *nsBlockedHost = [NSString stringWithUTF8String:reqHost.c_str()];
                  NSString *nsBlockedURL = [NSString stringWithUTF8String:url.c_str()];
                  NSString *nsPageHost = [NSString stringWithUTF8String:pageHost.c_str()];
                  dispatch_async(dispatch_get_main_queue(), ^{
                      id<CEFBridgeDelegate> del = eng.delegate;
                      if ([del respondsToSelector:@selector(cefBridge:didBlockTrackerForTab:blockedHost:blockedURL:pageHost:)]) {
                          [del cefBridge:eng
                              didBlockTrackerForTab:nsTabId
                                        blockedHost:nsBlockedHost
                                         blockedURL:nsBlockedURL
                                           pageHost:nsPageHost];
                      }
                  });
              }
              return RV_CANCEL;
          }
      }

      return RV_CONTINUE;
  }

  bool GetAuthCredentials(CefRefPtr<CefBrowser> browser,
                          const CefString &origin_url,
                          bool isProxy,
                          const CefString &host,
                          int port,
                          const CefString &realm,
                          const CefString &scheme,
                          CefRefPtr<CefAuthCallback> callback) override {
      CEFBridgeEngine *eng = engine_;
      if (!eng || !browser) return false;
      std::string tabId = [eng tabIdForBrowserIdThreadSafe:browser->GetIdentifier()];
      if (tabId.empty()) return false;

      NSString *nsTabId = [NSString stringWithUTF8String:tabId.c_str()];
      NSString *nsHost = ToNSString(host);
      NSString *nsRealm = ToNSString(realm);

      CefRefPtr<CefAuthCallback> cb = callback;
      dispatch_async(dispatch_get_main_queue(), ^{
          id<CEFBridgeDelegate> del = eng.delegate;
          if ([del respondsToSelector:@selector(cefBridge:didRequestHTTPAuthForTab:host:port:realm:isProxy:completion:)]) {
              [del cefBridge:eng
                  didRequestHTTPAuthForTab:nsTabId
                                      host:nsHost
                                      port:port
                                     realm:nsRealm
                                   isProxy:isProxy
                                completion:^(NSString * _Nullable username, NSString * _Nullable password) {
                                    if (username != nil) {
                                        cb->Continue(ToCefString(username), ToCefString(password));
                                    } else {
                                        cb->Cancel();
                                    }
                                }];
          } else {
              cb->Cancel();
          }
      });
      return true;
  }

  // --- CefDownloadHandler ---

  bool CanDownload(CefRefPtr<CefBrowser> browser,
                   const CefString &url,
                   const CefString &request_method) override {
      return true;
  }

  bool OnBeforeDownload(CefRefPtr<CefBrowser> browser,
                        CefRefPtr<CefDownloadItem> download_item,
                        const CefString &suggested_name,
                        CefRefPtr<CefBeforeDownloadCallback> callback) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return false;

      std::string dlDir;
      {
          std::lock_guard<std::mutex> lock(eng->_settings.mutex);
          dlDir = eng->_settings.downloadsPath;
      }
      NSString *nsDir = dlDir.empty()
          ? [NSHomeDirectory() stringByAppendingPathComponent:@"Downloads"]
          : [NSString stringWithUTF8String:dlDir.c_str()];
      NSString *targetPath = UniqueDownloadPath(nsDir, ToNSString(suggested_name));
      callback->Continue(ToCefString(targetPath), false);
      return true;
  }

  void OnDownloadUpdated(CefRefPtr<CefBrowser> browser,
                         CefRefPtr<CefDownloadItem> download_item,
                         CefRefPtr<CefDownloadItemCallback> callback) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng || !download_item || !download_item->IsValid()) return;

      int dlId = static_cast<int>(download_item->GetId());
      CEFBridgeDownloadState st = CEFBridgeDownloadStateInProgress;
      if (download_item->IsComplete()) {
          st = CEFBridgeDownloadStateCompleted;
          eng->_activeDownloads.erase(dlId);
      } else if (download_item->IsCanceled()) {
          st = CEFBridgeDownloadStateCanceled;
          eng->_activeDownloads.erase(dlId);
      } else if (download_item->IsInterrupted()) {
          st = CEFBridgeDownloadStateInterrupted;
          eng->_activeDownloads.erase(dlId);
      } else if (callback) {
          eng->_activeDownloads[dlId] = callback;
      }

      id<CEFBridgeDelegate> del = eng.delegate;
      if ([del respondsToSelector:@selector(cefBridge:didUpdateDownloadId:url:suggestedName:fullPath:mimeType:totalBytes:receivedBytes:percent:speed:state:)]) {
          [del cefBridge:eng
              didUpdateDownloadId:dlId
                              url:ToNSString(download_item->GetURL())
                    suggestedName:ToNSString(download_item->GetSuggestedFileName())
                         fullPath:ToNSString(download_item->GetFullPath())
                         mimeType:ToNSString(download_item->GetMimeType())
                       totalBytes:download_item->GetTotalBytes()
                    receivedBytes:download_item->GetReceivedBytes()
                          percent:download_item->GetPercentComplete()
                            speed:download_item->GetCurrentSpeed()
                            state:st];
      }
  }

  // --- CefJSDialogHandler ---

  bool OnJSDialog(CefRefPtr<CefBrowser> browser,
                  const CefString &origin_url,
                  JSDialogType dialog_type,
                  const CefString &message_text,
                  const CefString &default_prompt_text,
                  CefRefPtr<CefJSDialogCallback> callback,
                  bool &suppress_message) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return false;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return false;

      CEFBridgeJSDialogKind kind = CEFBridgeJSDialogKindAlert;
      if (dialog_type == JSDIALOGTYPE_CONFIRM) kind = CEFBridgeJSDialogKindConfirm;
      else if (dialog_type == JSDIALOGTYPE_PROMPT) kind = CEFBridgeJSDialogKindPrompt;

      id<CEFBridgeDelegate> del = eng.delegate;
      if (![del respondsToSelector:@selector(cefBridge:didRequestJSDialogForTab:originURL:kind:message:defaultPrompt:completion:)]) {
          return false;
      }

      CefRefPtr<CefJSDialogCallback> cb = callback;
      [del cefBridge:eng
          didRequestJSDialogForTab:[NSString stringWithUTF8String:rec->tabId.c_str()]
                         originURL:ToNSString(origin_url)
                              kind:kind
                           message:ToNSString(message_text)
                     defaultPrompt:ToNSString(default_prompt_text)
                        completion:^(BOOL accepted, NSString * _Nullable userInput) {
                            cb->Continue(accepted ? true : false, ToCefString(userInput));
                        }];
      return true;
  }

  bool OnBeforeUnloadDialog(CefRefPtr<CefBrowser> browser,
                            const CefString &message_text,
                            bool is_reload,
                            CefRefPtr<CefJSDialogCallback> callback) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return false;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return false;

      id<CEFBridgeDelegate> del = eng.delegate;
      if (![del respondsToSelector:@selector(cefBridge:didRequestJSDialogForTab:originURL:kind:message:defaultPrompt:completion:)]) {
          return false;
      }

      CefRefPtr<CefJSDialogCallback> cb = callback;
      [del cefBridge:eng
          didRequestJSDialogForTab:[NSString stringWithUTF8String:rec->tabId.c_str()]
                         originURL:[NSString stringWithUTF8String:rec->url.c_str()]
                              kind:CEFBridgeJSDialogKindBeforeUnload
                           message:ToNSString(message_text)
                     defaultPrompt:@""
                        completion:^(BOOL accepted, NSString * _Nullable userInput) {
                            cb->Continue(accepted ? true : false, CefString());
                        }];
      return true;
  }

  // --- CefFindHandler ---

  void OnFindResult(CefRefPtr<CefBrowser> browser,
                    int identifier,
                    int count,
                    const CefRect &selectionRect,
                    int activeMatchOrdinal,
                    bool finalUpdate) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return;

      id<CEFBridgeDelegate> del = eng.delegate;
      if ([del respondsToSelector:@selector(cefBridge:didUpdateFindForTab:activeMatch:matchCount:finalUpdate:)]) {
          [del cefBridge:eng
              didUpdateFindForTab:[NSString stringWithUTF8String:rec->tabId.c_str()]
                      activeMatch:activeMatchOrdinal
                       matchCount:count
                      finalUpdate:finalUpdate];
      }
  }

  // --- CefFocusHandler ---

  void OnGotFocus(CefRefPtr<CefBrowser> browser) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng || !browser) return;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];
      if (!rec) return;

      NSString *nsTabId = [NSString stringWithUTF8String:rec->tabId.c_str()];
      dispatch_async(dispatch_get_main_queue(), ^{
          id<CEFBridgeDelegate> del = eng.delegate;
          if ([del respondsToSelector:@selector(cefBridge:didFocusTab:)]) {
              [del cefBridge:eng didFocusTab:nsTabId];
          }
          [[NSNotificationCenter defaultCenter] postNotificationName:@"SafariumWebViewDidReceiveFocus"
                                                              object:eng
                                                            userInfo:@{@"tabId": nsTabId}];
      });
  }

  // --- CefKeyboardHandler ---

  bool OnPreKeyEvent(CefRefPtr<CefBrowser> browser,
                     const CefKeyEvent &event,
                     CefEventHandle os_event,
                     bool *is_keyboard_shortcut) override {
      CEF_REQUIRE_UI_THREAD();
      if (event.type != KEYEVENT_RAWKEYDOWN && event.type != KEYEVENT_KEYDOWN) {
          return false;
      }
      @try {
          NSEvent *nsEvent = (__bridge NSEvent *)os_event;
          if (!nsEvent || nsEvent.type != NSEventTypeKeyDown) {
              return false;
          }
          if (!ShouldForwardShortcutToApp(event, nsEvent)) {
              return false;
          }
          NSMenu *mainMenu = [NSApp mainMenu];
          if (mainMenu && [mainMenu performKeyEquivalent:nsEvent]) {
              return true;
          }
          NSWindow *keyWin = [NSApp keyWindow];
          if (keyWin && [keyWin performKeyEquivalent:nsEvent]) {
              return true;
          }
          // Direct F12 toggle for Web Inspector / DevTools when menu doesn't bind F12
          if (event.native_key_code == 111 &&
              !(event.modifiers & (EVENTFLAG_COMMAND_DOWN | EVENTFLAG_CONTROL_DOWN | EVENTFLAG_ALT_DOWN))) {
              CEFBridgeEngine *eng = engine_;
              auto rec = (eng && browser) ? [eng tabRecordForBrowserId:browser->GetIdentifier()] : nullptr;
              if (eng && rec && rec->browser) {
                  if (rec->browser->GetHost()->HasDevTools()) {
                      [eng closeDevToolsForTabWithId:[NSString stringWithUTF8String:rec->tabId.c_str()]];
                  } else {
                      [eng openDevToolsWindowForRecord:rec inspectX:0 inspectY:0 hasInspectPoint:NO];
                  }
                  return true;
              }
          }
      } @catch (NSException *ex) {
          NSLog(@"[Safarium] Caught NSException in OnPreKeyEvent: %@ (%@)", ex.name, ex.reason);
      }
      return false;
  }

  // --- CefContextMenuHandler ---

  void OnBeforeContextMenu(CefRefPtr<CefBrowser> browser,
                           CefRefPtr<CefFrame> frame,
                           CefRefPtr<CefContextMenuParams> params,
                           CefRefPtr<CefMenuModel> model) override {
      CEF_REQUIRE_UI_THREAD();
      if (!params || !model) return;

      if (!params->GetLinkUrl().empty()) {
          model->InsertItemAt(0, kMenuIdOpenLinkNewTab, "Open Link in New Tab");
          model->InsertSeparatorAt(1);
      }

      if (model->GetCount() > 0) {
          model->AddSeparator();
      }
      model->AddItem(kMenuIdViewSource, "Show Page Source");
      model->AddItem(kMenuIdInspectElement, "Inspect Element");

      CEFBridgeEngine *eng = engine_;
      auto rec = eng ? [eng tabRecordForBrowserId:browser->GetIdentifier()] : nullptr;
      if (eng && rec) {
          id<CEFBridgeDelegate> del = eng.delegate;
          if ([del respondsToSelector:@selector(cefBridge:didRequestContextMenuForTab:x:y:linkURL:sourceURL:pageURL:selectionText:isEditable:hasImage:)]) {
              NSString *link = params->GetLinkUrl().empty() ? nil : ToNSString(params->GetLinkUrl());
              NSString *src = params->GetSourceUrl().empty() ? nil : ToNSString(params->GetSourceUrl());
              NSString *sel = params->GetSelectionText().empty() ? nil : ToNSString(params->GetSelectionText());
              [del cefBridge:eng
                  didRequestContextMenuForTab:[NSString stringWithUTF8String:rec->tabId.c_str()]
                                            x:params->GetXCoord()
                                            y:params->GetYCoord()
                                      linkURL:link
                                    sourceURL:src
                                      pageURL:ToNSString(params->GetPageUrl())
                                selectionText:sel
                                   isEditable:params->IsEditable()
                                     hasImage:params->HasImageContents()];
          }
      }
  }

  bool OnContextMenuCommand(CefRefPtr<CefBrowser> browser,
                            CefRefPtr<CefFrame> frame,
                            CefRefPtr<CefContextMenuParams> params,
                            int command_id,
                            EventFlags event_flags) override {
      CEF_REQUIRE_UI_THREAD();
      CEFBridgeEngine *eng = engine_;
      if (!eng) return false;
      auto rec = [eng tabRecordForBrowserId:browser->GetIdentifier()];

      if (command_id == kMenuIdOpenLinkNewTab && params && !params->GetLinkUrl().empty()) {
          NSString *url = ToNSString(params->GetLinkUrl());
          NSString *srcTab = rec ? [NSString stringWithUTF8String:rec->tabId.c_str()] : nil;
          id<CEFBridgeDelegate> del = eng.delegate;
          if ([del respondsToSelector:@selector(cefBridge:didRequestNewTabWithURL:disposition:fromTab:)]) {
              [del cefBridge:eng
                  didRequestNewTabWithURL:url
                              disposition:CEFBridgePopupDispositionNewForegroundTab
                                  fromTab:srcTab];
          }
          return true;
      }

      if (command_id == kMenuIdInspectElement && rec) {
          [eng openDevToolsWindowForRecord:rec
                                  inspectX:params ? params->GetXCoord() : 0
                                  inspectY:params ? params->GetYCoord() : 0
                           hasInspectPoint:(params != nullptr)];
          return true;
      }

      if (command_id == kMenuIdViewSource && frame) {
          frame->ViewSource();
          return true;
      }

      return false;
  }

 private:
  __weak CEFBridgeEngine *engine_;
  IMPLEMENT_REFCOUNTING(SafariumCefClient);
};

// MARK: - CEFBridgeEngine Implementation

@implementation CEFBridgeEngine

+ (instancetype)sharedEngine {
    static CEFBridgeEngine *sInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sInstance = [[CEFBridgeEngine alloc] init];
    });
    return sInstance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _cefVersion = @CEF_VERSION;
        _chromiumVersion = [NSString stringWithFormat:@"%d.%d.%d.%d",
                            CHROME_VERSION_MAJOR, CHROME_VERSION_MINOR,
                            CHROME_VERSION_BUILD, CHROME_VERSION_PATCH];
        _isGPUAccelerated = YES;
        _isSmoothScrollEnabled = YES;
        _isChromeRuntime = YES;
        _loadedManually = false;
    }
    return self;
}

- (BOOL)initializeWithProfilePath:(NSString *)profilePath
                    downloadsPath:(NSString *)downloadsPath
                        userAgent:(nullable NSString *)userAgent
                      colorScheme:(CEFBridgeColorScheme)colorScheme
          injectOverlayScrollbars:(BOOL)overlayScrollbars
                    blockTrackers:(BOOL)blockTrackers
                        httpsOnly:(BOOL)httpsOnly
             extensionDirectories:(NSArray<NSString *> *)extensionDirs
                  smoothScrolling:(BOOL)smoothScrolling
                      hardwareGPU:(BOOL)hardwareGPU
                            error:(NSError * _Nullable * _Nullable)error {
    if (self.isInitialized) return YES;

    // Ensure profile & downloads directories exist
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:profilePath withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtPath:downloadsPath withIntermediateDirectories:YES attributes:nil error:nil];

    // Store initial runtime settings
    {
        std::lock_guard<std::mutex> lock(_settings.mutex);
        _settings.userAgent = userAgent ? std::string([userAgent UTF8String]) : "";
        _settings.downloadsPath = std::string([downloadsPath UTF8String]);
        _settings.overlayScrollbars = overlayScrollbars ? true : false;
        _settings.trackerBlocking = blockTrackers ? true : false;
        _settings.httpsOnly = httpsOnly ? true : false;
        _settings.smoothScrolling = smoothScrolling ? true : false;
        _settings.hardwareGPU = hardwareGPU ? true : false;
        _settings.colorScheme = colorScheme;
        _settings.extensionDirs.clear();
        for (NSString *dir in extensionDirs) {
            if (dir.length > 0) {
                _settings.extensionDirs.push_back(std::string([dir UTF8String]));
            }
        }
    }

    self.isGPUAccelerated = hardwareGPU;
    self.isSmoothScrollEnabled = smoothScrolling;

    // Load Chromium Embedded Framework dynamically from the app bundle
    _libraryLoader = std::make_unique<CefScopedLibraryLoader>();
    if (!_libraryLoader->LoadInMain()) {
        // Fallback for non-bundled test binaries: look in /Applications/Safarium.app or ThirdParty
        NSString *bundleFW = [[[NSBundle mainBundle] bundlePath]
            stringByAppendingPathComponent:@"Contents/Frameworks/Chromium Embedded Framework.framework/Chromium Embedded Framework"];
        NSArray<NSString *> *fallbacks = @[
            bundleFW,
            @"/Applications/Safarium.app/Contents/Frameworks/Chromium Embedded Framework.framework/Chromium Embedded Framework",
            @"/Volumes/XcodeDev/Projects/Safarium/ThirdParty/cef/current/Release/Chromium Embedded Framework.framework/Chromium Embedded Framework"
        ];
        bool loaded = false;
        for (NSString *path in fallbacks) {
            if ([fm fileExistsAtPath:path] && cef_load_library([path UTF8String])) {
                loaded = true;
                _loadedManually = true;
                break;
            }
        }
        if (!loaded) {
            _libraryLoader.reset();
            if (error) {
                *error = [NSError errorWithDomain:@"com.safarium.cef"
                                             code:1001
                                         userInfo:@{NSLocalizedDescriptionKey: @"Failed to load Chromium Embedded Framework.framework"}];
            }
            return NO;
        }
    }

    // Build CEF MainArgs from current process arguments
    NSArray<NSString *> *args = [[NSProcessInfo processInfo] arguments];
    std::vector<std::string> argStrings;
    std::vector<char *> argv;
    argStrings.reserve(args.count);
    argv.reserve(args.count);
    for (NSString *a in args) {
        argStrings.emplace_back([a UTF8String]);
        argv.push_back(argStrings.back().data());
    }
    CefMainArgs main_args(static_cast<int>(argv.size()), argv.data());

    _cefApp = new SafariumCefApp(self);
    _cefClient = new SafariumCefClient(self);

    CefSettings cefSettings;
    cefSettings.no_sandbox = 1;
    cefSettings.external_message_pump = 1;
    cefSettings.persist_session_cookies = 1;
    cefSettings.log_severity = LOGSEVERITY_WARNING;

    NSString *logFile = [profilePath stringByAppendingPathComponent:@"cef_debug.log"];
    CefString(&cefSettings.log_file).FromString([logFile UTF8String]);
    CefString(&cefSettings.root_cache_path).FromString([profilePath UTF8String]);
    CefString(&cefSettings.cache_path).FromString([profilePath UTF8String]);

    if (userAgent.length > 0) {
        CefString(&cefSettings.user_agent).FromString([userAgent UTF8String]);
    }

    // Resolve bundle paths explicitly when running inside a .app bundle
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
    if ([bundlePath hasSuffix:@".app"]) {
        NSString *fwPath = [bundlePath stringByAppendingPathComponent:@"Contents/Frameworks/Chromium Embedded Framework.framework"];
        NSString *helperPath = [bundlePath stringByAppendingPathComponent:@"Contents/Frameworks/Safarium Helper.app/Contents/MacOS/Safarium Helper"];
        if ([fm fileExistsAtPath:fwPath]) {
            CefString(&cefSettings.main_bundle_path).FromString([bundlePath UTF8String]);
            CefString(&cefSettings.framework_dir_path).FromString([fwPath UTF8String]);
        }
        if ([fm fileExistsAtPath:helperPath]) {
            CefString(&cefSettings.browser_subprocess_path).FromString([helperPath UTF8String]);
        }
    }

    _messagePump = [[SafariumMessagePump alloc] init];

    if (!CefInitialize(main_args, cefSettings, _cefApp.get(), nullptr)) {
        _cefApp = nullptr;
        _cefClient = nullptr;
        _messagePump = nil;
        if (error) {
            *error = [NSError errorWithDomain:@"com.safarium.cef"
                                         code:1002
                                     userInfo:@{NSLocalizedDescriptionKey: @"CefInitialize() failed"}];
        }
        return NO;
    }

    self.isInitialized = YES;
    [_messagePump start];
    return YES;
}

- (void)shutdown {
    if (!self.isInitialized) return;
    self.isInitialized = NO;

    [_messagePump stop];
    _messagePump = nil;

    // Close all open tabs
    std::vector<CefRefPtr<CefBrowser>> browsers;
    for (auto &kv : _tabsById) {
        kv.second->isClosing = true;
        if (kv.second->devToolsWindow) {
            [kv.second->devToolsWindow close];
            kv.second->devToolsWindow = nil;
        }
        if (kv.second->browser) {
            browsers.push_back(kv.second->browser);
        }
    }
    for (auto &b : browsers) {
        b->GetHost()->CloseBrowser(true);
    }

    // Pump briefly to let browsers close cleanly before CefShutdown
    for (int i = 0; i < 15 && !_tabsById.empty(); i++) {
        CefDoMessageLoopWork();
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }

    _tabsById.clear();
    _activeDownloads.clear();
    _privateContext = nullptr;
    _cefClient = nullptr;
    _cefApp = nullptr;

    CefShutdown();

    if (_loadedManually) {
        cef_unload_library();
        _loadedManually = false;
    }
    _libraryLoader.reset();
}

// MARK: - Internal Helpers

- (std::shared_ptr<TabRecord>)tabRecordForBrowserId:(int)browserId {
    std::string tabId = [self tabIdForBrowserIdThreadSafe:browserId];
    if (tabId.empty()) return nullptr;
    auto it = _tabsById.find(tabId);
    return (it != _tabsById.end()) ? it->second : nullptr;
}

- (std::string)tabIdForBrowserIdThreadSafe:(int)browserId {
    std::lock_guard<std::mutex> lock(_browserMapMutex);
    auto it = _tabIdByBrowserId.find(browserId);
    return (it != _tabIdByBrowserId.end()) ? it->second : "";
}

- (std::string)pageHostForBrowserIdThreadSafe:(int)browserId {
    std::lock_guard<std::mutex> lock(_browserMapMutex);
    auto it = _pageHostByBrowserId.find(browserId);
    return (it != _pageHostByBrowserId.end()) ? it->second : "";
}

- (void)emitNavigationStateForRecord:(const std::shared_ptr<TabRecord> &)rec {
    if (!rec) return;
    id<CEFBridgeDelegate> del = self.delegate;
    if (![del respondsToSelector:@selector(cefBridge:didUpdateStateForTab:url:title:isLoading:progress:canGoBack:canGoForward:isHTTPS:certSubject:certIssuer:certValidFrom:certValidUntil:certHasErrors:certStatus:faviconURL:isAudioPlaying:isMuted:zoomFactor:)]) {
        return;
    }

    BOOL isHTTPS = NO;
    NSString *certSubject = @"";
    NSString *certIssuer = @"";
    NSDate *certValidFrom = nil;
    NSDate *certValidUntil = nil;
    BOOL certHasErrors = NO;
    NSString *certStatus = @"";

    if (rec->url.rfind("https://", 0) == 0 || rec->url.rfind("HTTPS://", 0) == 0) {
        isHTTPS = YES;
        certStatus = @"Encrypted (TLS)";
    }

    if (rec->browser) {
        auto host = rec->browser->GetHost();
        rec->isMuted = host->IsAudioMuted();
        auto entry = host->GetVisibleNavigationEntry();
        if (entry && entry->IsValid()) {
            auto ssl = entry->GetSSLStatus();
            if (ssl) {
                if (ssl->IsSecureConnection()) {
                    isHTTPS = YES;
                }
                cef_cert_status_t st = ssl->GetCertStatus();
                certHasErrors = (st != CERT_STATUS_NONE);
                certStatus = certHasErrors ? @"Certificate Warning" : (isHTTPS ? @"Verified TLS Connection" : @"Not Secure");
                auto cert = ssl->GetX509Certificate();
                if (cert) {
                    if (cert->GetSubject()) certSubject = ToNSString(cert->GetSubject()->GetDisplayName());
                    if (cert->GetIssuer()) certIssuer = ToNSString(cert->GetIssuer()->GetDisplayName());
                    certValidFrom = BaseTimeToNSDate(cert->GetValidStart());
                    certValidUntil = BaseTimeToNSDate(cert->GetValidExpiry());
                }
            }
        }
    }

    NSString *nsTabId = [NSString stringWithUTF8String:rec->tabId.c_str()];
    NSString *nsURL = [NSString stringWithUTF8String:rec->url.c_str()];
    NSString *nsTitle = [NSString stringWithUTF8String:rec->title.c_str()];
    NSString *nsFav = rec->faviconURL.empty() ? nil : [NSString stringWithUTF8String:rec->faviconURL.c_str()];

    [del cefBridge:self
        didUpdateStateForTab:nsTabId
                         url:nsURL
                       title:nsTitle
                   isLoading:rec->isLoading
                    progress:rec->loadingProgress
                   canGoBack:rec->canGoBack
                canGoForward:rec->canGoForward
                     isHTTPS:isHTTPS
                 certSubject:certSubject
                  certIssuer:certIssuer
               certValidFrom:certValidFrom
              certValidUntil:certValidUntil
               certHasErrors:certHasErrors
                  certStatus:certStatus
                  faviconURL:nsFav
              isAudioPlaying:rec->isAudioPlaying
                     isMuted:rec->isMuted
                  zoomFactor:rec->zoomFactor];
}

// MARK: - Multi-Tab Lifecycle

- (NSView *)createTabWithId:(NSString *)tabId
                 initialURL:(nullable NSString *)url
                  isPrivate:(BOOL)isPrivate
                      frame:(NSRect)frame {
    NSRect initialFrame = frame;
    if (initialFrame.size.width < 10 || initialFrame.size.height < 10) {
        initialFrame = NSMakeRect(0, 0, 1200, 800);
    }

    SafariumTabHostView *hostView = [[SafariumTabHostView alloc] initWithFrame:initialFrame tabId:tabId];

    // Resolve effective light/dark appearance so new tabs never flash white in Dark Mode
    BOOL isDarkMode = NO;
    CEFBridgeColorScheme currentScheme;
    {
        std::lock_guard<std::mutex> lock(_settings.mutex);
        currentScheme = _settings.colorScheme;
    }
    if (currentScheme == CEFBridgeColorSchemeDark) {
        isDarkMode = YES;
    } else if (currentScheme == CEFBridgeColorSchemeSystem) {
        NSAppearanceName match = [[NSApp effectiveAppearance] bestMatchFromAppearancesWithNames:@[
            NSAppearanceNameAqua,
            NSAppearanceNameDarkAqua
        ]];
        isDarkMode = [match isEqualToString:NSAppearanceNameDarkAqua];
    }
    if (hostView.layer) {
        hostView.layer.backgroundColor = isDarkMode
            ? [NSColor colorWithSRGBRed:30.0 / 255.0 green:30.0 / 255.0 blue:30.0 / 255.0 alpha:1.0].CGColor
            : [NSColor whiteColor].CGColor;
    }

    auto rec = std::make_shared<TabRecord>();
    rec->tabId = std::string([tabId UTF8String]);
    rec->hostView = hostView;
    rec->isPrivate = isPrivate ? true : false;
    std::string startURL = (url && url.length > 0) ? std::string([url UTF8String]) : "about:blank";
    rec->url = startURL;
    _tabsById[rec->tabId] = rec;

    if (!self.isInitialized || !_cefClient) {
        return hostView;
    }

    CefWindowInfo windowInfo;
    CefRect cefBounds(0, 0,
                      static_cast<int>(initialFrame.size.width),
                      static_cast<int>(initialFrame.size.height));
    windowInfo.SetAsChild((__bridge CefWindowHandle)hostView, cefBounds);
    windowInfo.runtime_style = CEF_RUNTIME_STYLE_ALLOY;

    CefBrowserSettings browserSettings;
    browserSettings.background_color = isDarkMode
        ? CefColorSetARGB(255, 30, 30, 30)
        : CefColorSetARGB(255, 255, 255, 255);

    CefRefPtr<CefRequestContext> reqCtx = nullptr;
    if (isPrivate) {
        if (!_privateContext) {
            CefRequestContextSettings rcs;
            rcs.persist_session_cookies = 0;
            _privateContext = CefRequestContext::CreateContext(rcs, nullptr);
        }
        reqCtx = _privateContext;
    }

    CefBrowserHost::CreateBrowser(windowInfo, _cefClient.get(), startURL, browserSettings, nullptr, reqCtx);
    return hostView;
}

- (void)destroyTabWithId:(NSString *)tabId {
    if (!tabId) return;
    std::string key([tabId UTF8String]);
    auto it = _tabsById.find(key);
    if (it == _tabsById.end()) return;

    auto rec = it->second;
    rec->isClosing = true;
    if (rec->devToolsWindow) {
        [rec->devToolsWindow close];
        rec->devToolsWindow = nil;
    }

    // Immediately detach hostView and cefView from SafariBrowserWindow BEFORE
    // CloseBrowser(true) so CEF cannot send performClose: to SafariBrowserWindow.
    if (rec->hostView) {
        rec->hostView.cefChildView = nil;
        if (rec->hostView.superview) {
            [rec->hostView removeFromSuperview];
        }
    }

    if (rec->browser) {
        NSView *cefView = (__bridge NSView *)rec->browser->GetHost()->GetWindowHandle();
        if (cefView && cefView.superview) {
            [cefView removeFromSuperview];
        }
        rec->browser->GetHost()->CloseBrowser(true);
    } else {
        _tabsById.erase(it);
    }
}

- (nullable NSView *)viewForTabId:(NSString *)tabId {
    if (!tabId) return nil;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    return (it != _tabsById.end()) ? it->second->hostView : nil;
}

- (void)showTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    auto rec = it->second;
    bool wasHidden = rec->isHidden;
    rec->isHidden = false;
    if (rec->hostView && rec->hostView.hidden) {
        rec->hostView.hidden = NO;
    }
    [rec->hostView syncChildFrame];
    if (wasHidden && rec->browser) {
        rec->browser->GetHost()->WasHidden(false);
    }
}

- (void)hideTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    auto rec = it->second;
    bool wasHidden = rec->isHidden;
    rec->isHidden = true;
    if (rec->hostView && !rec->hostView.hidden) {
        rec->hostView.hidden = YES;
    }
    if (!wasHidden && rec->browser) {
        rec->browser->GetHost()->WasHidden(true);
    }
}

- (void)resizeTabWithId:(NSString *)tabId size:(NSSize)size {
    if (!tabId || size.width <= 0 || size.height <= 0) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    auto rec = it->second;
    if (!rec->hostView) return;

    NSSize curSize = rec->hostView.frame.size;
    BOOL sizeChanged = (std::fabs(curSize.width - size.width) >= 0.5 ||
                        std::fabs(curSize.height - size.height) >= 0.5);
    NSView *child = rec->hostView.cefChildView;
    NSRect targetBounds = NSMakeRect(0, 0, size.width, size.height);
    BOOL childInSync = (!child || (child.superview == rec->hostView && NSEqualRects(child.frame, targetBounds)));

    if (!sizeChanged && childInSync) {
        return;
    }

    if (sizeChanged) {
        [rec->hostView setFrameSize:size];
    }
    [rec->hostView syncChildFrame];
    if (sizeChanged && rec->browser) {
        rec->browser->GetHost()->NotifyMoveOrResizeStarted();
    }
}

- (void)focusTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    auto rec = it->second;
    if (rec->browser) {
        rec->browser->GetHost()->SetFocus(true);
    }
}

// MARK: - Navigation

- (void)navigateTabWithId:(NSString *)tabId toURL:(NSString *)url {
    if (!tabId || !url) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    auto rec = it->second;
    std::string u([url UTF8String]);
    rec->url = u;
    if (rec->browser && rec->browser->GetMainFrame()) {
        rec->browser->GetMainFrame()->LoadURL(u);
    } else {
        rec->pendingURL = u;
    }
}

- (void)goBackTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it != _tabsById.end() && it->second->browser && it->second->browser->CanGoBack()) {
        it->second->browser->GoBack();
    }
}

- (void)goForwardTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it != _tabsById.end() && it->second->browser && it->second->browser->CanGoForward()) {
        it->second->browser->GoForward();
    }
}

- (void)reloadTabWithId:(NSString *)tabId ignoreCache:(BOOL)ignoreCache {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it != _tabsById.end() && it->second->browser) {
        if (ignoreCache) it->second->browser->ReloadIgnoreCache();
        else it->second->browser->Reload();
    }
}

- (void)stopLoadingTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it != _tabsById.end() && it->second->browser) {
        it->second->browser->StopLoad();
    }
}

- (NSArray<NSDictionary<NSString *, id> *> *)navigationHistoryForTabWithId:(NSString *)tabId {
    if (!tabId) return @[];
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end() || !it->second->browser) return @[];
    CefRefPtr<HistoryEntryCollector> visitor(new HistoryEntryCollector());
    it->second->browser->GetHost()->GetNavigationEntries(visitor.get(), false);
    return visitor->entries;
}

// MARK: - Audio & Zoom

- (void)setMuted:(BOOL)muted forTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    it->second->isMuted = muted ? true : false;
    if (it->second->browser) {
        it->second->browser->GetHost()->SetAudioMuted(muted ? true : false);
    }
}

- (void)setZoomFactor:(double)factor forTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    double clamped = std::max(0.25, std::min(5.0, factor));
    it->second->zoomFactor = clamped;
    if (it->second->browser) {
        it->second->browser->GetHost()->SetZoomLevel(ZoomFactorToCefLevel(clamped));
    }
    [self emitNavigationStateForRecord:it->second];
}

- (void)zoomInTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    double cur = it->second->zoomFactor;
    if (it->second->browser) {
        cur = CefLevelToZoomFactor(it->second->browser->GetHost()->GetZoomLevel());
    }
    double next = cur;
    for (double step : StandardZoomSteps()) {
        if (step > cur + 0.01) {
            next = step;
            break;
        }
    }
    [self setZoomFactor:next forTabWithId:tabId];
}

- (void)zoomOutTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    double cur = it->second->zoomFactor;
    if (it->second->browser) {
        cur = CefLevelToZoomFactor(it->second->browser->GetHost()->GetZoomLevel());
    }
    double prev = cur;
    const auto &steps = StandardZoomSteps();
    for (auto rit = steps.rbegin(); rit != steps.rend(); ++rit) {
        if (*rit < cur - 0.01) {
            prev = *rit;
            break;
        }
    }
    [self setZoomFactor:prev forTabWithId:tabId];
}

- (void)resetZoomTabWithId:(NSString *)tabId {
    if (!tabId) return;
    [self setZoomFactor:1.0 forTabWithId:tabId];
}

// MARK: - Find in Page

- (void)findInTabWithId:(NSString *)tabId
                   text:(NSString *)text
                forward:(BOOL)forward
              matchCase:(BOOL)matchCase
               findNext:(BOOL)findNext {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end() || !it->second->browser) return;
    if (!text || text.length == 0) {
        it->second->browser->GetHost()->StopFinding(true);
        return;
    }
    it->second->browser->GetHost()->Find(ToCefString(text), forward, matchCase, findNext);
}

- (void)stopFindingInTabWithId:(NSString *)tabId clearSelection:(BOOL)clearSelection {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it != _tabsById.end() && it->second->browser) {
        it->second->browser->GetHost()->StopFinding(clearSelection);
    }
}

// MARK: - DevTools & Page Actions

- (void)openDevToolsWindowForRecord:(const std::shared_ptr<TabRecord> &)rec
                           inspectX:(NSInteger)x
                           inspectY:(NSInteger)y
                    hasInspectPoint:(BOOL)hasPoint {
    if (!rec || !rec->browser) return;

    // CEF 156 requires Chrome style for DevTools (Alloy style / SetAsChild parent_view
    // triggers FATAL "Alloy style is not supported for this browser").
    // Let CEF create the native Chrome-style DevTools window and position it on the
    // same screen as the tab (or secondary display when SAFARIUM_LAUNCH_DISPLAY=secondary).
    NSRect appKitRect = NSMakeRect(120, 120, 960, 680);
    NSScreen *targetScreen = rec->hostView.window.screen;
    const char *launchDisplay = getenv("SAFARIUM_LAUNCH_DISPLAY");
    if ((!targetScreen || (launchDisplay && strcmp(launchDisplay, "secondary") == 0)) &&
        launchDisplay && strcmp(launchDisplay, "secondary") == 0) {
        for (NSScreen *scr in [NSScreen screens]) {
            if (scr.frame.origin.x >= 2048.0) {
                targetScreen = scr;
                break;
            }
        }
    }
    if (targetScreen) {
        NSRect vf = targetScreen.visibleFrame;
        CGFloat w = std::min<CGFloat>(960, vf.size.width - 80);
        CGFloat h = std::min<CGFloat>(680, vf.size.height - 80);
        appKitRect = NSMakeRect(vf.origin.x + 40, vf.origin.y + 40, w, h);
    }

    // Convert AppKit bottom-left coordinates to CEF top-left coordinates using primary screen height
    CGFloat primaryHeight = [NSScreen screens].firstObject.frame.size.height;
    int cefX = static_cast<int>(appKitRect.origin.x);
    int cefY = static_cast<int>(primaryHeight - (appKitRect.origin.y + appKitRect.size.height));
    int cefW = static_cast<int>(appKitRect.size.width);
    int cefH = static_cast<int>(appKitRect.size.height);

    CefWindowInfo devWinInfo;
    devWinInfo.runtime_style = CEF_RUNTIME_STYLE_CHROME;
    devWinInfo.bounds = CefRect(cefX, cefY, cefW, cefH);
    CefString(&devWinInfo.window_name).FromString("Safarium Web Inspector");

    CefBrowserSettings devSettings;
    CefPoint inspectPt = hasPoint ? CefPoint(static_cast<int>(x), static_cast<int>(y)) : CefPoint();
    CefRefPtr<CefClient> devClient(new SafariumDevToolsClient(appKitRect));
    rec->browser->GetHost()->ShowDevTools(devWinInfo, devClient, devSettings, inspectPt);
}

- (void)openDevToolsForTabWithId:(NSString *)tabId
                        inspectX:(NSInteger)x
                        inspectY:(NSInteger)y
                 hasInspectPoint:(BOOL)hasPoint {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it != _tabsById.end()) {
        [self openDevToolsWindowForRecord:it->second inspectX:x inspectY:y hasInspectPoint:hasPoint];
    }
}

- (void)closeDevToolsForTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end()) return;
    if (it->second->browser) {
        it->second->browser->GetHost()->CloseDevTools();
    }
    if (it->second->devToolsWindow) {
        [it->second->devToolsWindow close];
        it->second->devToolsWindow = nil;
    }
}

- (void)printTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it != _tabsById.end() && it->second->browser) {
        it->second->browser->GetHost()->Print();
    }
}

- (void)viewSourceForTabWithId:(NSString *)tabId {
    if (!tabId) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it != _tabsById.end() && it->second->browser && it->second->browser->GetMainFrame()) {
        it->second->browser->GetMainFrame()->ViewSource();
    }
}

- (void)executeJavaScript:(NSString *)script inTabWithId:(NSString *)tabId {
    if (!tabId || !script) return;
    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it != _tabsById.end() && it->second->browser && it->second->browser->GetMainFrame()) {
        auto frame = it->second->browser->GetMainFrame();
        frame->ExecuteJavaScript(ToCefString(script), frame->GetURL(), 0);
    }
}

- (void)cancelDownloadWithId:(NSInteger)downloadId {
    auto it = _activeDownloads.find(static_cast<int>(downloadId));
    if (it != _activeDownloads.end()) {
        it->second->Cancel();
        _activeDownloads.erase(it);
    }
}

// MARK: - Settings Hooks

- (void)updateUserAgent:(nullable NSString *)userAgent {
    std::lock_guard<std::mutex> lock(_settings.mutex);
    _settings.userAgent = (userAgent && userAgent.length > 0) ? std::string([userAgent UTF8String]) : "";
}

- (void)updateColorScheme:(CEFBridgeColorScheme)colorScheme {
    {
        std::lock_guard<std::mutex> lock(_settings.mutex);
        _settings.colorScheme = colorScheme;
    }
    if (!self.isInitialized) return;
    auto ctx = CefRequestContext::GetGlobalContext();
    if (!ctx) return;

    cef_color_variant_t variant = CEF_COLOR_VARIANT_SYSTEM;
    if (colorScheme == CEFBridgeColorSchemeLight) variant = CEF_COLOR_VARIANT_LIGHT;
    else if (colorScheme == CEFBridgeColorSchemeDark) variant = CEF_COLOR_VARIANT_DARK;
    ctx->SetChromeColorScheme(variant, 0);
}

- (void)setOverlayScrollbarsEnabled:(BOOL)enabled {
    {
        std::lock_guard<std::mutex> lock(_settings.mutex);
        _settings.overlayScrollbars = enabled ? true : false;
    }
    std::string js = OverlayScrollbarInjectJS(enabled ? true : false);
    for (auto &kv : _tabsById) {
        auto &b = kv.second->browser;
        if (b && b->GetMainFrame()) {
            b->GetMainFrame()->ExecuteJavaScript(js, b->GetMainFrame()->GetURL(), 0);
        }
    }
}

- (void)setTrackerBlockingEnabled:(BOOL)enabled {
    std::lock_guard<std::mutex> lock(_settings.mutex);
    _settings.trackerBlocking = enabled ? true : false;
}

- (void)setHTTPSOnlyEnabled:(BOOL)enabled {
    std::lock_guard<std::mutex> lock(_settings.mutex);
    _settings.httpsOnly = enabled ? true : false;
}

- (void)setDownloadsPath:(NSString *)downloadsPath {
    if (!downloadsPath || downloadsPath.length == 0) return;
    std::lock_guard<std::mutex> lock(_settings.mutex);
    _settings.downloadsPath = std::string([downloadsPath UTF8String]);
}

- (void)setExtensionDirectories:(NSArray<NSString *> *)dirs {
    std::lock_guard<std::mutex> lock(_settings.mutex);
    _settings.extensionDirs.clear();
    for (NSString *d in dirs) {
        if (d.length > 0) {
            _settings.extensionDirs.push_back(std::string([d UTF8String]));
        }
    }
}

- (void)clearBrowsingDataCache:(BOOL)clearCache
                       cookies:(BOOL)clearCookies
                    completion:(nullable void (^)(void))completion {
    if (!self.isInitialized) {
        if (completion) completion();
        return;
    }
    auto ctx = CefRequestContext::GetGlobalContext();
    if (!ctx) {
        if (completion) completion();
        return;
    }

    dispatch_group_t group = dispatch_group_create();
    if (clearCache) {
        dispatch_group_enter(group);
        ctx->ClearHttpCache(new ClearCompletionCallback(group));
    }
    if (clearCookies) {
        auto cm = ctx->GetCookieManager(nullptr);
        if (cm) {
            dispatch_group_enter(group);
            if (!cm->DeleteCookies("", "", new DeleteCookiesDoneCallback(group))) {
                dispatch_group_leave(group);
            }
        }
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (completion) completion();
    });
}

- (void)fetchURL:(NSString *)urlString
      completion:(void (^)(NSData * _Nullable data, NSInteger statusCode))completion {
    if (!completion) return;
    if (!self.isInitialized || !urlString || urlString.length == 0) {
        completion(nil, 0);
        return;
    }

    CefRefPtr<CefRequest> req = CefRequest::Create();
    req->SetURL(ToCefString(urlString));
    req->SetMethod("GET");
    req->SetFlags(UR_FLAG_SKIP_CACHE | UR_FLAG_NO_RETRY_ON_5XX);

    CefRefPtr<SimpleURLRequestClient> client(new SimpleURLRequestClient(completion));
    CefURLRequest::Create(req, client, CefRequestContext::GetGlobalContext());
}

- (void)captureSnapshotForTabWithId:(NSString *)tabId
                         completion:(void (^)(NSImage * _Nullable image))completion {
    if (!completion) return;
    if (!self.isInitialized || !tabId || tabId.length == 0) {
        completion(nil);
        return;
    }

    auto it = _tabsById.find(std::string([tabId UTF8String]));
    if (it == _tabsById.end() || !it->second->browser || !it->second->browser->GetHost()) {
        completion(nil);
        return;
    }

    auto host = it->second->browser->GetHost();
    CefRefPtr<SnapshotDevToolsObserver> observer(new SnapshotDevToolsObserver(completion));
    CefRefPtr<CefRegistration> reg = host->AddDevToolsMessageObserver(observer.get());

    CefRefPtr<CefDictionaryValue> params = CefDictionaryValue::Create();
    params->SetString("format", "jpeg");
    params->SetInt("quality", 68);
    params->SetBool("fromSurface", true);

    int msgId = host->ExecuteDevToolsMethod(0, "Page.captureScreenshot", params);
    if (msgId <= 0) {
        reg = nullptr;
        completion(nil);
        return;
    }
    observer->Attach(msgId, reg);
}

@end
