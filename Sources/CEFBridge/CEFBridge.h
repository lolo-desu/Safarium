#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Custom NSApplication subclass implementing CEF's CefAppProtocol
/// (isHandlingSendEvent / setHandlingSendEvent:) required on macOS.
/// Configured via NSPrincipalClass in Info.plist.
@interface SafariumApplication : NSApplication
- (BOOL)isHandlingSendEvent;
- (void)setHandlingSendEvent:(BOOL)handlingSendEvent;
@end

/// Disposition codes matching BrowserPopupDisposition.
typedef NS_ENUM(NSInteger, CEFBridgePopupDisposition) {
    CEFBridgePopupDispositionNewForegroundTab = 0,
    CEFBridgePopupDispositionNewBackgroundTab = 1,
    CEFBridgePopupDispositionNewWindow = 2,
    CEFBridgePopupDispositionCurrentTab = 3,
};

/// Download states matching BrowserDownloadState.
typedef NS_ENUM(NSInteger, CEFBridgeDownloadState) {
    CEFBridgeDownloadStateInProgress = 0,
    CEFBridgeDownloadStateCompleted = 1,
    CEFBridgeDownloadStateCanceled = 2,
    CEFBridgeDownloadStateInterrupted = 3,
};

/// JS dialog kinds matching BrowserJSDialogKind.
typedef NS_ENUM(NSInteger, CEFBridgeJSDialogKind) {
    CEFBridgeJSDialogKindAlert = 0,
    CEFBridgeJSDialogKindConfirm = 1,
    CEFBridgeJSDialogKindPrompt = 2,
    CEFBridgeJSDialogKindBeforeUnload = 3,
};

/// Color scheme values matching BrowserColorScheme.
typedef NS_ENUM(NSInteger, CEFBridgeColorScheme) {
    CEFBridgeColorSchemeSystem = 0,
    CEFBridgeColorSchemeLight = 1,
    CEFBridgeColorSchemeDark = 2,
};

@class CEFBridgeEngine;

@protocol CEFBridgeDelegate <NSObject>
@optional

- (void)cefBridge:(CEFBridgeEngine *)engine
    didUpdateStateForTab:(NSString *)tabId
                     url:(NSString *)url
                   title:(NSString *)title
               isLoading:(BOOL)isLoading
                progress:(double)progress
               canGoBack:(BOOL)canGoBack
            canGoForward:(BOOL)canGoForward
                 isHTTPS:(BOOL)isHTTPS
             certSubject:(NSString *)certSubject
              certIssuer:(NSString *)certIssuer
           certValidFrom:(nullable NSDate *)certValidFrom
          certValidUntil:(nullable NSDate *)certValidUntil
           certHasErrors:(BOOL)certHasErrors
              certStatus:(NSString *)certStatus
              faviconURL:(nullable NSString *)faviconURL
          isAudioPlaying:(BOOL)isAudioPlaying
                 isMuted:(BOOL)isMuted
              zoomFactor:(double)zoomFactor;

- (void)cefBridge:(CEFBridgeEngine *)engine
 didUpdateFavicon:(nullable NSImage *)image
              url:(nullable NSString *)url
           forTab:(NSString *)tabId;

- (void)cefBridge:(CEFBridgeEngine *)engine
      didHoverURL:(nullable NSString *)url
           forTab:(NSString *)tabId;

- (void)cefBridge:(CEFBridgeEngine *)engine
    didRequestNewTabWithURL:(NSString *)url
                disposition:(CEFBridgePopupDisposition)disposition
                    fromTab:(nullable NSString *)sourceTabId;

- (void)cefBridge:(CEFBridgeEngine *)engine
    didUpdateDownloadId:(NSInteger)downloadId
                    url:(NSString *)url
          suggestedName:(NSString *)suggestedName
               fullPath:(NSString *)fullPath
               mimeType:(NSString *)mimeType
             totalBytes:(int64_t)totalBytes
          receivedBytes:(int64_t)receivedBytes
                percent:(NSInteger)percent
                  speed:(int64_t)speed
                  state:(CEFBridgeDownloadState)state;

- (void)cefBridge:(CEFBridgeEngine *)engine
    didRequestJSDialogForTab:(NSString *)tabId
                   originURL:(NSString *)originURL
                        kind:(CEFBridgeJSDialogKind)kind
                     message:(NSString *)message
               defaultPrompt:(NSString *)defaultPrompt
                  completion:(void (^)(BOOL accepted, NSString * _Nullable userInput))completion;

- (void)cefBridge:(CEFBridgeEngine *)engine
    didRequestHTTPAuthForTab:(NSString *)tabId
                        host:(NSString *)host
                        port:(NSInteger)port
                       realm:(NSString *)realm
                     isProxy:(BOOL)isProxy
                  completion:(void (^)(NSString * _Nullable username, NSString * _Nullable password))completion;

- (void)cefBridge:(CEFBridgeEngine *)engine
    didRequestContextMenuForTab:(NSString *)tabId
                              x:(double)x
                              y:(double)y
                        linkURL:(nullable NSString *)linkURL
                      sourceURL:(nullable NSString *)sourceURL
                        pageURL:(NSString *)pageURL
                  selectionText:(nullable NSString *)selectionText
                     isEditable:(BOOL)isEditable
                       hasImage:(BOOL)hasImage;

- (void)cefBridge:(CEFBridgeEngine *)engine
    didUpdateFindForTab:(NSString *)tabId
            activeMatch:(NSInteger)activeMatch
             matchCount:(NSInteger)matchCount
            finalUpdate:(BOOL)finalUpdate;

- (void)cefBridge:(CEFBridgeEngine *)engine
    didBlockTrackerForTab:(NSString *)tabId
              blockedHost:(NSString *)blockedHost
               blockedURL:(NSString *)blockedURL
                 pageHost:(NSString *)pageHost;

- (void)cefBridge:(CEFBridgeEngine *)engine didCloseTab:(NSString *)tabId;

- (void)cefBridge:(CEFBridgeEngine *)engine didFocusTab:(NSString *)tabId;

- (void)cefBridgeDidFinishInitialSetup:(CEFBridgeEngine *)engine;

@end

/// Singleton Objective-C facade over the C++ CEF 156 multi-tab browser engine.
@interface CEFBridgeEngine : NSObject

+ (instancetype)sharedEngine;

@property (nonatomic, weak, nullable) id<CEFBridgeDelegate> delegate;
@property (nonatomic, readonly) BOOL isInitialized;
@property (nonatomic, readonly, copy) NSString *cefVersion;
@property (nonatomic, readonly, copy) NSString *chromiumVersion;
@property (nonatomic, readonly) BOOL isGPUAccelerated;
@property (nonatomic, readonly) BOOL isSmoothScrollEnabled;
@property (nonatomic, readonly) BOOL isChromeRuntime;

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
                            error:(NSError * _Nullable * _Nullable)error;

- (void)shutdown;

// Multi-tab lifecycle
- (NSView *)createTabWithId:(NSString *)tabId
                 initialURL:(nullable NSString *)url
                  isPrivate:(BOOL)isPrivate
                      frame:(NSRect)frame;
- (void)destroyTabWithId:(NSString *)tabId;
- (nullable NSView *)viewForTabId:(NSString *)tabId;
- (void)showTabWithId:(NSString *)tabId;
- (void)hideTabWithId:(NSString *)tabId;
- (void)resizeTabWithId:(NSString *)tabId size:(NSSize)size;
- (void)focusTabWithId:(NSString *)tabId;

// Navigation
- (void)navigateTabWithId:(NSString *)tabId toURL:(NSString *)url;
- (void)goBackTabWithId:(NSString *)tabId;
- (void)goForwardTabWithId:(NSString *)tabId;
- (void)reloadTabWithId:(NSString *)tabId ignoreCache:(BOOL)ignoreCache;
- (void)stopLoadingTabWithId:(NSString *)tabId;
- (NSArray<NSDictionary<NSString *, id> *> *)navigationHistoryForTabWithId:(NSString *)tabId;

// Audio & Zoom
- (void)setMuted:(BOOL)muted forTabWithId:(NSString *)tabId;
- (void)setZoomFactor:(double)factor forTabWithId:(NSString *)tabId;
- (void)zoomInTabWithId:(NSString *)tabId;
- (void)zoomOutTabWithId:(NSString *)tabId;
- (void)resetZoomTabWithId:(NSString *)tabId;

// Find in Page
- (void)findInTabWithId:(NSString *)tabId
                   text:(NSString *)text
                forward:(BOOL)forward
              matchCase:(BOOL)matchCase
               findNext:(BOOL)findNext;
- (void)stopFindingInTabWithId:(NSString *)tabId clearSelection:(BOOL)clearSelection;

// DevTools & Page Actions
- (void)openDevToolsForTabWithId:(NSString *)tabId
                        inspectX:(NSInteger)x
                        inspectY:(NSInteger)y
                 hasInspectPoint:(BOOL)hasPoint;
- (void)closeDevToolsForTabWithId:(NSString *)tabId;
- (void)printTabWithId:(NSString *)tabId;
- (void)viewSourceForTabWithId:(NSString *)tabId;
- (void)executeJavaScript:(NSString *)script inTabWithId:(NSString *)tabId;
- (void)cancelDownloadWithId:(NSInteger)downloadId;

// Settings Hooks
- (void)updateUserAgent:(nullable NSString *)userAgent;
- (void)updateColorScheme:(CEFBridgeColorScheme)colorScheme;
- (void)setOverlayScrollbarsEnabled:(BOOL)enabled;
- (void)setTrackerBlockingEnabled:(BOOL)enabled;
- (void)setHTTPSOnlyEnabled:(BOOL)enabled;
- (void)setDownloadsPath:(NSString *)downloadsPath;
- (void)setExtensionDirectories:(NSArray<NSString *> *)dirs;
- (void)clearBrowsingDataCache:(BOOL)clearCache
                       cookies:(BOOL)clearCookies
                    completion:(nullable void (^)(void))completion;

/// Perform an HTTP GET through Chromium's network stack (honoring system proxy & TLS).
- (void)fetchURL:(NSString *)urlString
      completion:(void (^)(NSData * _Nullable data, NSInteger statusCode))completion;

/// Capture a GPU-composited screenshot thumbnail of a tab via Chrome DevTools Protocol
/// (`Page.captureScreenshot`), working cleanly even for Video/WebGL/Metal content.
- (void)captureSnapshotForTabWithId:(NSString *)tabId
                         completion:(void (^)(NSImage * _Nullable image))completion;

@end

NS_ASSUME_NONNULL_END
