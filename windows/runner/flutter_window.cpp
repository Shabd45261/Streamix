#include "flutter_window.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <optional>
#include <utility>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::string ExtractRepoLink(const wchar_t* command_line) {
  if (command_line == nullptr) return std::string();
  const std::wstring cmd(command_line);
  const std::wstring marker = L"cloudstreamrepo://";
  const size_t start = cmd.find(marker);
  if (start == std::wstring::npos) return std::string();
  size_t end = start;
  while (end < cmd.size()) {
    const wchar_t c = cmd[end];
    if (c == L' ' || c == L'\t' || c == L'"' || c == L'\'') break;
    ++end;
  }
  const std::wstring link = cmd.substr(start, end - start);
  if (link.empty()) return std::string();
  const int size = WideCharToMultiByte(CP_UTF8, 0, link.c_str(),
                                       static_cast<int>(link.size()), nullptr,
                                       0, nullptr, nullptr);
  if (size <= 0) return std::string();
  std::string utf8(static_cast<size_t>(size), '\0');
  WideCharToMultiByte(CP_UTF8, 0, link.c_str(),
                      static_cast<int>(link.size()), utf8.data(), size,
                      nullptr, nullptr);
  return utf8;
}

bool ReadBoolArgument(const flutter::EncodableValue* arguments,
                      const char* key,
                      bool fallback) {
  if (arguments == nullptr) return fallback;
  if (const bool* direct = std::get_if<bool>(arguments)) return *direct;
  if (const flutter::EncodableMap* map =
          std::get_if<flutter::EncodableMap>(arguments)) {
    auto it = map->find(flutter::EncodableValue(key));
    if (it != map->end()) {
      if (const bool* value = std::get_if<bool>(&it->second)) return *value;
    }
  }
  return fallback;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  launch_link_ = ExtractRepoLink(GetCommandLineW());
  launch_link_taken_ = launch_link_.empty();

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "streamix/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleWindowMethod(call, std::move(result)); });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::HandleWindowMethod(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "setFullScreen") {
    const bool full =
        ReadBoolArgument(call.arguments(), "fullScreen", !is_full_screen_);
    SetFullScreen(full);
    result->Success(flutter::EncodableValue(is_full_screen_));
  } else if (method == "toggleFullScreen") {
    SetFullScreen(!is_full_screen_);
    result->Success(flutter::EncodableValue(is_full_screen_));
  } else if (method == "isFullScreen") {
    result->Success(flutter::EncodableValue(is_full_screen_));
  } else if (method == "takeLaunchLink") {
    const std::string link = launch_link_taken_ ? std::string() : launch_link_;
    launch_link_taken_ = true;
    result->Success(flutter::EncodableValue(link));
  } else {
    result->NotImplemented();
  }
}

void FlutterWindow::SetFullScreen(bool full_screen) {
  HWND hwnd = GetHandle();
  if (!hwnd || full_screen == is_full_screen_) return;

  if (full_screen) {
    // Remember everything needed to put the window back exactly where it was.
    windowed_placement_.length = sizeof(WINDOWPLACEMENT);
    GetWindowPlacement(hwnd, &windowed_placement_);
    windowed_style_ = GetWindowLongPtr(hwnd, GWL_STYLE);
    windowed_ex_style_ = GetWindowLongPtr(hwnd, GWL_EXSTYLE);

    // Cover the whole monitor the window lives on, not just its work area
    // (the work area is what leaves the taskbar visible).
    HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    MONITORINFO info{};
    info.cbSize = sizeof(MONITORINFO);
    GetMonitorInfo(monitor, &info);
    const RECT monitor_rect = info.rcMonitor;

    // A maximized window keeps its zoomed placement even after its frame is
    // removed, so restore it first and let the explicit bounds below win.
    if (IsZoomed(hwnd) || IsIconic(hwnd)) {
      ShowWindow(hwnd, SW_RESTORE);
    }

    // Borderless popup, topmost while fullscreen so it also covers the
    // taskbar. WS_EX_APPWINDOW keeps the window on the taskbar.
    SetWindowLongPtr(hwnd, GWL_STYLE,
                     (windowed_style_ & ~WS_OVERLAPPEDWINDOW) | WS_POPUP |
                         WS_VISIBLE);
    SetWindowLongPtr(hwnd, GWL_EXSTYLE,
                     (windowed_ex_style_ & ~WS_EX_CLIENTEDGE) |
                         WS_EX_APPWINDOW);
    SetWindowPos(hwnd, HWND_TOPMOST, monitor_rect.left, monitor_rect.top,
                 monitor_rect.right - monitor_rect.left,
                 monitor_rect.bottom - monitor_rect.top,
                 SWP_FRAMECHANGED | SWP_SHOWWINDOW);
    SetForegroundWindow(hwnd);
    is_full_screen_ = true;
  } else {
    is_full_screen_ = false;
    SetWindowLongPtr(hwnd, GWL_STYLE, windowed_style_);
    SetWindowLongPtr(hwnd, GWL_EXSTYLE, windowed_ex_style_);
    SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED);
    // Restore size, position and maximized state in one go.
    SetWindowPlacement(hwnd, &windowed_placement_);
    SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED);
    SetForegroundWindow(hwnd);
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
