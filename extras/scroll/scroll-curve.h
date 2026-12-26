#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>

// Trabajar en píxeles por milisegundo evita interpretar los paquetes pequeños
// de un touchpad de alta frecuencia como un movimiento rápido.
class ScrollCurve {
public:
    double factor(double distance, std::int64_t now) {
        const auto elapsed = now - previousTime;
        previousTime = now;
        const bool sameDirection = distance * previousDistance > 0;
        previousDistance = distance;
        if (!sameDirection || elapsed < 0 || elapsed >= pauseMs) {
            gain = 1;
            return gain;
        }
        const double speed = std::abs(distance) / std::max<double>(elapsed, minimumIntervalMs);
        const double progress = std::clamp((speed - slow) / (fast - slow), 0.0, 1.0);
        const double target = 1 + (maximumGain - 1) * progress * progress * (3 - 2 * progress);
        // Aumentar de a poco. Al frenar, recuperar precisión inmediatamente.
        gain = std::min(target, gain + maximumStep);
        return gain;
    }

private:
    static constexpr int pauseMs = 150;
    static constexpr int minimumIntervalMs = 8;
    static constexpr double slow = 0.16;
    static constexpr double fast = 0.75;
    static constexpr double maximumGain = 2.2;
    static constexpr double maximumStep = 0.4;
    std::int64_t previousTime = 0;
    double previousDistance = 0;
    double gain = 1;
};
