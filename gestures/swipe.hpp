#pragma once

#include <algorithm>
#include <charconv>
#include <cmath>
#include <cstring>
#include <string>
#include <string_view>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

namespace Regulus {

// 累积位移。按 Hyprland 0.53 的阈值选定主轴，反向时不切换面板。
struct Swipe {
    unsigned fingers = 0;
    double x = 0, y = 0, progress = 0;
    std::string_view target;

    template <class Sink>
    void end(bool cancelled, Sink& out) noexcept {
        if (!target.empty())
            out(target, progress, cancelled ? "cancel" : "end");
        *this = {};
    }

    template <class Sink>
    void begin(unsigned count, Sink& out) noexcept {
        end(true, out);
        if (count == 3 || count == 4)
            fingers = count;
    }

    template <class Sink>
    void update(unsigned count, double dx, double dy, Sink& out) noexcept {
        if (fingers == 0)
            return;
        if (count != fingers || !std::isfinite(dx) || !std::isfinite(dy))
            return end(true, out);
        x += dx;
        y += dy;
        if (target.empty()) {
            if (std::abs(x) < 5 && std::abs(y) < 5)
                return;
            if (std::abs(x) > std::abs(y)) {
                if (fingers != 3)
                    return end(true, out);
                target = "workspace";
                x = dx; // 与原生横滑一致，计入选定主轴的第一帧
            } else if (fingers == 3)
                target = "overview";
            else
                target = y < 0 ? "dock" : "top";
            out(target, 0, "begin");
        }
        const double distance = target == "workspace" ? -x / 300.0 :
                                target == "overview" ? -y / 180.0 :
                                target == "dock" ? -y / 140.0 : y / 140.0;
        progress = std::clamp(distance, -1.0, 1.0);
        out(target, progress, "move");
    }
};

// 插件为合成器进程的一部分。发送失败直接丢帧，不阻塞合成器。
// 每个包都携带绝对进度，外壳可随时重新绑定同一路径。
class Channel {
    int fd = -1;
    sockaddr_un address{};

  public:
    Channel() = default;
    Channel(const Channel&) = delete;
    Channel& operator=(const Channel&) = delete;
    ~Channel() { reset(); }

    void reset() noexcept {
        if (fd >= 0)
            ::close(fd);
        fd = -1;
    }

    bool open(std::string_view runtime, std::string_view id) {
        reset();
        if (runtime.empty() || runtime.front() != '/' || id.empty() || id.contains('/'))
            return false;
        if (id.size() > 32)
            id.remove_prefix(id.size() - 32);
        const auto path = std::string(runtime) + "/rg-" + std::string(id) + ".sock";
        if (path.size() >= sizeof(address.sun_path))
            return false;
        address = {};
        address.sun_family = AF_UNIX;
        std::memcpy(address.sun_path, path.c_str(), path.size() + 1);
        fd = ::socket(AF_UNIX, SOCK_DGRAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
        return fd >= 0;
    }

    void operator()(std::string_view target, double value, std::string_view phase) const noexcept {
        if (fd < 0 || target.size() > 10 || phase.size() > 8)
            return;
        char buf[48];
        auto p = std::copy(target.begin(), target.end(), buf);
        *p++ = ' ';
        const auto result = std::to_chars(p, buf + 36, value, std::chars_format::fixed, 5);
        if (result.ec != std::errc{})
            return;
        p = result.ptr;
        *p++ = ' ';
        p = std::copy(phase.begin(), phase.end(), p);
        ::sendto(fd, buf, p - buf, MSG_DONTWAIT | MSG_NOSIGNAL,
                 reinterpret_cast<const sockaddr*>(&address), sizeof(address));
    }
};

} // namespace Regulus
