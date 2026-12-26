#include "../extras/scroll/scroll-curve.h"
#include <cassert>

int main() {
    ScrollCurve wheel;
    // Una rueda lenta y un touchpad preciso conservan el avance original.
    for (int instant = 0; instant < 1000; instant += 100) assert(wheel.factor(-15, instant) == 1);
    ScrollCurve touchpad;
    for (int instant = 0; instant < 1000; instant += 8) assert(touchpad.factor(1, instant) == 1);

    const auto first = touchpad.factor(8, 1000);
    const auto second = touchpad.factor(8, 1008);
    const auto third = touchpad.factor(8, 1016);
    assert(first > 1 && second > first && third > second);
    assert(std::abs(touchpad.factor(20, 1024) - third) < 1e-12);
    assert(touchpad.factor(1, 1032) == 1);
    assert(wheel.factor(-15, 925) > 1);
    assert(wheel.factor(15, 950) == 1);
    assert(wheel.factor(15, 975) > 1);
    assert(wheel.factor(15, 1125) == 1);
    assert(wheel.factor(15, 1100) == 1);
}
