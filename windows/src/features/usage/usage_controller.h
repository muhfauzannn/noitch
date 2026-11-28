#pragma once

#include <windows.h>

#include <memory>

#include "island/compositor.h"
#include "island/painter.h"
#include "ai_limits.h"
#include "claude_limit_source.h"
#include "usage_layout.h"
#include "usage_settings.h"
#include "usage_scene.h"
#include "usage_source.h"

namespace noitch {

// Owns what the usage page knows. The pager tells it when the page is shown and hidden; while
// hidden, nothing is read or scheduled, and after a grace period nothing is kept.
class UsageController {
public:
    static constexpr UINT_PTR kTickTimer = 4;
    static constexpr UINT_PTR kReleaseTimer = 5;

    void Initialize(HWND window, Compositor* compositor) {
        window_ = window;
        compositor_ = compositor;
    }

    void Apply(const UsageSettings& settings);
    void PageWillShow(Painter& painter, const UsageLayout& layout, float left, float scale);
    void PageWillHide();
    void DeviceLost();
    bool Exists() const { return scene_.Exists(); }

    // True for a message the usage page owns.
    bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

private:
    void Release();
    void Refresh();
    void Render();
    void UpdateClaudeLimits(const ToolLimits& limits);
    // The last good numbers per tool, read from the cache file once per showing.
    std::optional<ToolLimits> Remembered(const char* tool);
    void Remember(const char* tool, const ToolLimits& limits, double asOf);

    HWND window_ = nullptr;
    Compositor* compositor_ = nullptr;
    UsageSettings settings_;
    bool isShown_ = false;
    // When Claude's limits were last asked for, so a longer refresh choice is honored; 0 is never.
    double lastFetch_ = 0;
    bool isFetching_ = false;
    UsageScene scene_;
    std::unique_ptr<UsageSource> source_;
    ToolLimits claudeLimits_ = ToolLimits::Failed(LimitProblem::Loading);
    // Only the current request can complete this fetch.
    uintptr_t claudeGeneration_ = 0;
    bool loadedCache_ = false;
    std::optional<ToolLimits> rememberedClaude_;
    std::optional<ToolLimits> rememberedCodex_;
};

}  // namespace noitch
