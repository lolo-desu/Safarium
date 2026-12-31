// SafariumChromeABI.h
// Pure C99 ABI contract between Native Chromium 159 (//chrome) and SafariumUI.framework (SwiftUI/AppKit).
//
// Architecture (Arc-style):
// - Chromium owns NSApplication / MessagePumpNSApplication, Browser, BrowserView,
//   NativeWidgetMac, TabStripModel, WebContents, ToolbarActionsModel, ExtensionActionViewController,
//   DownloadManager, FindTabHelper, DevTools, and real Chrome Web Store install sheets.
// - When SafariumUI.framework is present (and SAFARIUM_NATIVE_UI != "0"), Chromium collapses
//   its Views top chrome (TabStrip, Toolbar, Bookmarks, SidePanel) to 0x0 and dlopen()s
//   SafariumUI.framework, resolving "SafariumUIEntryPoint".
// - SafariumUI.framework mounts our macOS 26 Tahoe Liquid Glass SwiftUI hierarchy into Chromium's
//   real NSWindow and reports the live webpage viewport rectangle (x, y, width, height, visible)
//   in window top-left DIPs so Chromium's real ContentsWebView (WebContentsViewCocoa) sits
//   pixel-perfectly inside SwiftUI's webpage slot.
//
// Threading contract:
// - ALL functions in SafariumHostAPI MUST be called on the main (UI) thread.
// - ALL callbacks in SafariumUIAPI are guaranteed to be invoked on the main (UI) thread.
// - All const char* and byte buffer pointers passed in callbacks are valid ONLY for the duration
//   of the callback; Swift/C++ receivers MUST copy strings/bytes if retaining them.

#ifndef SAFARIUM_CHROME_ABI_H_
#define SAFARIUM_CHROME_ABI_H_

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SAFARIUM_ABI_VERSION 1u

// Opaque numeric identifiers (0 == invalid / none).
typedef int64_t SafariumBrowserId;
typedef int64_t SafariumTabId;
typedef int32_t SafariumDownloadId;

// Download lifecycle states (matches BrowserDownloadState in Swift).
typedef enum SafariumDownloadState {
  SAFARIUM_DOWNLOAD_IN_PROGRESS = 0,
  SAFARIUM_DOWNLOAD_COMPLETED = 1,
  SAFARIUM_DOWNLOAD_CANCELED = 2,
  SAFARIUM_DOWNLOAD_INTERRUPTED = 3,
} SafariumDownloadState;

// Preferred color scheme (matches BrowserColorScheme in Swift).
typedef enum SafariumColorScheme {
  SAFARIUM_COLOR_SCHEME_SYSTEM = 0,
  SAFARIUM_COLOR_SCHEME_LIGHT = 1,
  SAFARIUM_COLOR_SCHEME_DARK = 2,
} SafariumColorScheme;

// Engine version and capability metadata delivered on engine startup.
typedef struct SafariumEngineInfo {
  const char* engine_name;       // e.g. "Chromium 159 (Native //chrome)"
  const char* chromium_version;  // e.g. "159.0.8154.112"
  bool is_gpu_accelerated;
  bool is_widevine_enabled;
  bool is_proprietary_codecs_enabled;
} SafariumEngineInfo;

// Snapshot of a tab's navigation, loading, TLS certificate, audio, and zoom state.
typedef struct SafariumTabState {
  SafariumTabId tab_id;
  const char* url;               // Non-NULL UTF-8 string
  const char* title;             // Non-NULL UTF-8 string
  bool is_loading;
  double loading_progress;       // 0.0 .. 1.0
  bool can_go_back;
  bool can_go_forward;
  bool is_https;
  const char* cert_subject;      // Non-NULL UTF-8 string (may be "")
  const char* cert_issuer;       // Non-NULL UTF-8 string (may be "")
  double cert_valid_from_epoch;  // Unix seconds, 0 if unavailable
  double cert_valid_until_epoch; // Unix seconds, 0 if unavailable
  bool cert_has_errors;
  const char* cert_status;       // Non-NULL UTF-8 string (may be "")
  const char* favicon_url;       // Nullable UTF-8 string
  bool is_audio_playing;
  bool is_muted;
  double zoom_factor;            // 1.0 == 100%
} SafariumTabState;

// Entry in a tab's back/forward navigation history stack.
typedef struct SafariumHistoryItem {
  int32_t index;
  const char* title;
  const char* url;
  bool is_current;
} SafariumHistoryItem;

// Installed Chrome extension action item for Safarium's toolbar & Extensions settings.
typedef struct SafariumExtensionItem {
  const char* id;                // 32-char Chrome extension ID
  const char* name;              // Display name
  const char* version;           // Manifest version string
  const char* description;       // Short description
  const char* badge_text;        // Action badge text (may be "")
  uint32_t badge_bg_rgba;        // 0xRRGGBBAA (0 if default)
  const char* tooltip;           // Action tooltip / title
  const uint8_t* icon_png_bytes; // Nullable PNG bytes for toolbar icon
  size_t icon_png_len;
  bool is_enabled;
  bool has_popup;
  bool is_pinned;
} SafariumExtensionItem;

// Download progress / completion event.
typedef struct SafariumDownloadInfo {
  SafariumDownloadId download_id;
  const char* url;
  const char* suggested_filename;
  const char* full_path;
  const char* mime_type;
  int64_t total_bytes;
  int64_t received_bytes;
  int32_t percent_complete;      // 0..100, or -1 if indeterminate
  int64_t current_speed;         // bytes/sec
  SafariumDownloadState state;
} SafariumDownloadInfo;

// Async / sync helper callbacks invoked on the main thread.
typedef void (*SafariumVoidCallback)(void* ctx);
typedef void (*SafariumHistoryCallback)(void* ctx,
                                        const SafariumHistoryItem* items,
                                        size_t count);
typedef void (*SafariumSnapshotCallback)(void* ctx,
                                         const uint8_t* png_bytes,
                                         size_t png_len);
typedef void (*SafariumFetchCallback)(void* ctx,
                                      const uint8_t* body_bytes,
                                      size_t body_len,
                                      int32_t http_status);

// ============================================================================
// SafariumHostAPI: Functions implemented by Chromium and called by SwiftUI.
// ============================================================================
typedef struct SafariumHostAPI {
  uint32_t abi_version;          // Must equal SAFARIUM_ABI_VERSION
  uint32_t struct_size;          // sizeof(SafariumHostAPI)

  // --- Window & Viewport Hosting ---
  // Embeds Safarium's SwiftUI NSHostingView (passed as opaque NSView*) inside
  // Chromium's NSWindow contentView cleanly beneath WebContentsViewCocoa,
  // auto-resizing with the window.
  void (*attach_ui_view)(SafariumBrowserId browser_id, void* ns_view);

  // Sets Chromium's real ContentsWebView (WebContentsViewCocoa) viewport rect
  // in window top-left DIP coordinates (origin at top-left of NSWindow contentView).
  // When visible == false (e.g. Start Page or Tab Overview), Chromium hides
  // WebContentsViewCocoa so SwiftUI renders full-bleed with zero occlusion.
  void (*set_viewport_rect)(SafariumBrowserId browser_id,
                            double x,
                            double y,
                            double width,
                            double height,
                            bool visible);

  // Returns the underlying NSWindow* (as opaque void*) for a BrowserId, or NULL.
  void* (*get_ns_window)(SafariumBrowserId browser_id);

  // Opens a new native Chromium browser window (normal or incognito).
  // initial_url may be NULL/empty. Returns the new SafariumBrowserId (or 0 on failure).
  SafariumBrowserId (*create_browser_window)(bool is_private,
                                             const char* initial_url);

  // Closes a native Chromium browser window.
  void (*close_browser_window)(SafariumBrowserId browser_id);

  // --- Tab Management (TabStripModel) ---
  // Creates a new tab in browser_id. insert_index < 0 appends at the end.
  // initial_url may be NULL or "about:blank". Returns the new SafariumTabId.
  SafariumTabId (*create_tab)(SafariumBrowserId browser_id,
                              const char* initial_url,
                              bool select,
                              int32_t insert_index);

  void (*select_tab)(SafariumBrowserId browser_id, SafariumTabId tab_id);
  void (*close_tab)(SafariumBrowserId browser_id, SafariumTabId tab_id);
  void (*move_tab)(SafariumBrowserId browser_id,
                   SafariumTabId tab_id,
                   int32_t to_index);
  void (*set_tab_pinned)(SafariumBrowserId browser_id,
                         SafariumTabId tab_id,
                         bool pinned);
  SafariumTabId (*duplicate_tab)(SafariumBrowserId browser_id,
                                 SafariumTabId tab_id);
  void (*focus_tab)(SafariumBrowserId browser_id, SafariumTabId tab_id);

  // --- Navigation (WebContents / NavigationController) ---
  void (*navigate)(SafariumTabId tab_id, const char* url);
  void (*go_back)(SafariumTabId tab_id);
  void (*go_forward)(SafariumTabId tab_id);
  void (*reload)(SafariumTabId tab_id, bool ignore_cache);
  void (*stop_loading)(SafariumTabId tab_id);
  void (*get_navigation_history)(SafariumTabId tab_id,
                                 SafariumHistoryCallback callback,
                                 void* ctx);

  // --- Audio & Zoom ---
  void (*set_muted)(SafariumTabId tab_id, bool muted);
  void (*set_zoom_factor)(SafariumTabId tab_id, double zoom_factor);
  void (*zoom_in)(SafariumTabId tab_id);
  void (*zoom_out)(SafariumTabId tab_id);
  void (*reset_zoom)(SafariumTabId tab_id);

  // --- Find-in-Page (FindTabHelper) ---
  void (*find_in_page)(SafariumTabId tab_id,
                       const char* text,
                       bool forward,
                       bool match_case,
                       bool find_next);
  void (*stop_finding)(SafariumTabId tab_id, bool clear_selection);

  // --- DevTools, Page Actions & GPU Snapshots ---
  void (*open_devtools)(SafariumTabId tab_id,
                        int32_t inspect_x,
                        int32_t inspect_y,
                        bool has_inspect_point);
  void (*close_devtools)(SafariumTabId tab_id);
  void (*print_page)(SafariumTabId tab_id);
  void (*view_source)(SafariumTabId tab_id);
  void (*execute_javascript)(SafariumTabId tab_id, const char* script);
  void (*capture_snapshot)(SafariumTabId tab_id,
                           SafariumSnapshotCallback callback,
                           void* ctx);

  // --- Real Chrome Extensions (ToolbarActionsModel + ExtensionActionViewController) ---
  // Immediately pushes the latest extension list via ui_api->on_extensions_changed.
  void (*refresh_extensions)(SafariumBrowserId browser_id);

  // Triggers the extension's chrome.action: opens its real Chrome extension popup
  // anchored to (anchor_x, anchor_y, anchor_w, anchor_h) in window top-left DIPs,
  // or invokes its background action click handler if it has no popup.
  void (*trigger_extension_action)(SafariumBrowserId browser_id,
                                   const char* extension_id,
                                   double anchor_x,
                                   double anchor_y,
                                   double anchor_w,
                                   double anchor_h);

  void (*open_chrome_web_store)(SafariumBrowserId browser_id);
  void (*open_extensions_page)(SafariumBrowserId browser_id);
  void (*set_extension_enabled)(SafariumBrowserId browser_id,
                                const char* extension_id,
                                bool enabled);
  void (*uninstall_extension)(SafariumBrowserId browser_id,
                              const char* extension_id);
  void (*load_unpacked_extension)(SafariumBrowserId browser_id,
                                  const char* directory_path);

  // --- Downloads (DownloadManager) ---
  void (*cancel_download)(SafariumDownloadId download_id);
  void (*reveal_download)(SafariumDownloadId download_id);
  void (*set_downloads_directory)(const char* path);

  // --- Profile & Engine Settings ---
  void (*set_color_scheme)(SafariumColorScheme scheme);
  void (*set_user_agent)(const char* user_agent_or_null);
  void (*clear_browsing_data)(bool clear_cache,
                              bool clear_cookies,
                              SafariumVoidCallback callback,
                              void* ctx);
  void (*fetch_url)(const char* url,
                    SafariumFetchCallback callback,
                    void* ctx);
  void (*quit_app)(void);
} SafariumHostAPI;

// ============================================================================
// SafariumUIAPI: Callbacks implemented by SafariumUI.framework and called by Chromium.
// ============================================================================
typedef struct SafariumUIAPI {
  uint32_t abi_version;          // Must equal SAFARIUM_ABI_VERSION
  uint32_t struct_size;          // sizeof(SafariumUIAPI)
  void* user_data;               // Opaque context passed back to every callback

  // --- Engine & Browser Window Lifecycle ---
  void (*on_engine_ready)(void* user_data, const SafariumEngineInfo* info);
  void (*on_browser_created)(void* user_data,
                             SafariumBrowserId browser_id,
                             void* ns_window,
                             bool is_private);
  void (*on_browser_closing)(void* user_data, SafariumBrowserId browser_id);
  void (*on_browser_focus_changed)(void* user_data,
                                   SafariumBrowserId browser_id,
                                   bool is_key);

  // --- TabStripModel Events ---
  void (*on_tab_inserted)(void* user_data,
                          SafariumBrowserId browser_id,
                          SafariumTabId tab_id,
                          int32_t index,
                          bool is_active,
                          bool is_pinned,
                          const char* initial_url);
  void (*on_tab_activated)(void* user_data,
                           SafariumBrowserId browser_id,
                           SafariumTabId old_tab_id,
                           SafariumTabId new_tab_id,
                           int32_t new_index);
  void (*on_tab_moved)(void* user_data,
                       SafariumBrowserId browser_id,
                       SafariumTabId tab_id,
                       int32_t from_index,
                       int32_t to_index);
  void (*on_tab_removed)(void* user_data,
                         SafariumBrowserId browser_id,
                         SafariumTabId tab_id,
                         int32_t old_index);
  void (*on_tab_pinned_changed)(void* user_data,
                                SafariumBrowserId browser_id,
                                SafariumTabId tab_id,
                                bool is_pinned);

  // --- WebContents & Find-in-Page Events ---
  void (*on_tab_navigation_state_changed)(void* user_data,
                                          SafariumBrowserId browser_id,
                                          const SafariumTabState* state);
  void (*on_tab_favicon_updated)(void* user_data,
                                 SafariumBrowserId browser_id,
                                 SafariumTabId tab_id,
                                 const char* favicon_url,
                                 const uint8_t* png_bytes,
                                 size_t png_len);
  void (*on_tab_hover_url)(void* user_data,
                           SafariumBrowserId browser_id,
                           SafariumTabId tab_id,
                           const char* url);
  void (*on_tab_web_contents_focused)(void* user_data,
                                      SafariumBrowserId browser_id,
                                      SafariumTabId tab_id);
  void (*on_find_result)(void* user_data,
                         SafariumBrowserId browser_id,
                         SafariumTabId tab_id,
                         int32_t active_match_ordinal,
                         int32_t match_count,
                         bool is_final_update);

  // --- Chrome Extensions Events ---
  void (*on_extensions_changed)(void* user_data,
                                SafariumBrowserId browser_id,
                                const SafariumExtensionItem* items,
                                size_t count);

  // --- Download Events ---
  void (*on_download_updated)(void* user_data,
                              const SafariumDownloadInfo* info);

  // --- Shutdown ---
  void (*on_shutdown)(void* user_data);
} SafariumUIAPI;

// Entry point symbol exported by SafariumUI.framework:
//   @_cdecl("SafariumUIEntryPoint")
// Chromium calls this once after dlopen(). Returning true activates Safarium native UI.
// Returning false cleanly falls back to standard Chromium/Helium UI.
typedef bool (*SafariumUIEntryPointFn)(const SafariumHostAPI* host_api,
                                       SafariumUIAPI* out_ui_api);

#define SAFARIUM_UI_ENTRY_POINT_SYMBOL "SafariumUIEntryPoint"

#ifdef __cplusplus
}  // extern "C"
#endif

#endif  // SAFARIUM_CHROME_ABI_H_
