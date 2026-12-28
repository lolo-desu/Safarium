#import <Foundation/Foundation.h>

#include "include/cef_app.h"
#include "include/wrapper/cef_library_loader.h"

namespace {

class SafariumHelperApp : public CefApp {
 public:
  SafariumHelperApp() = default;

 private:
  IMPLEMENT_REFCOUNTING(SafariumHelperApp);
};

}  // namespace

int main(int argc, char* argv[]) {
  @autoreleasepool {
    // Load the CEF framework library dynamically from the parent app bundle's
    // Contents/Frameworks directory (required on macOS).
    CefScopedLibraryLoader library_loader;
    if (!library_loader.LoadInHelper()) {
      return 1;
    }

    CefMainArgs main_args(argc, argv);
    CefRefPtr<SafariumHelperApp> app(new SafariumHelperApp());
    return CefExecuteProcess(main_args, app.get(), nullptr);
  }
}
