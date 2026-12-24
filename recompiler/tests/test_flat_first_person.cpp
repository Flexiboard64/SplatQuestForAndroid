#include "hooks/flat_first_person.h"
#include <cmath>
#include <cstdio>
#include <stdexcept>

static void check(bool condition, const char* message) {
    if (!condition) throw std::runtime_error(message);
}

static bool near(float a, float b) {
    return std::fabs(a - b) < 1e-5f;
}

int main() {
    try {
        const float player[3] = {3.0f, 4.0f, 5.0f};
        const float focus[3] = {3.0f, 16.0f, 5.0f};
        const float game_pos[3] = {3.0f, 10.0f, 15.0f};
        const float game_at[3] = {3.0f, 10.0f, 5.0f};
        rbrew_flat_view::View view{};
        check(rbrew_flat_view::make_first_person_view(player, focus, game_pos, game_at, view),
              "valid game camera should produce a first-person view");
        check(near(view.position[0], 3.0f) && near(view.position[1], 16.0f) && near(view.position[2], 5.0f),
              "view should originate at player eye height");
        check(near(view.target[0], 3.0f) && near(view.target[1], 16.0f) && near(view.target[2], -5.0f),
              "view should preserve the game's camera direction");
        check(near(view.up[0], 0.0f) && near(view.up[1], 1.0f) && near(view.up[2], 0.0f),
              "flat view should keep the horizon upright");

        const float no_eye_height[3] = {3.0f, 4.5f, 5.0f};
        check(rbrew_flat_view::make_first_person_view(player, no_eye_height, game_pos, game_at, view),
              "unusable measured eye height should use the safe default");
        check(near(view.position[1], 16.0f), "default eye height should remain stable");

        const float invalid_direction[3] = {3.0f, 10.0f, 15.0f};
        check(!rbrew_flat_view::make_first_person_view(player, focus, game_pos, invalid_direction, view),
              "degenerate camera direction should not replace the game view");
    } catch (const std::exception& error) {
        std::fprintf(stderr, "FAIL: %s\n", error.what());
        return 1;
    }
    return 0;
}
