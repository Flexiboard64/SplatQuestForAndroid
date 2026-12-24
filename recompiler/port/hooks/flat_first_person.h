#pragma once

#include <cmath>

namespace rbrew_flat_view {

struct View {
    float position[3];
    float target[3];
    float up[3];
};

inline bool make_first_person_view(const float player[3], const float focus[3], const float game_pos[3],
                                   const float game_at[3], View& view) {
    float dx = game_at[0] - game_pos[0];
    float dy = game_at[1] - game_pos[1];
    float dz = game_at[2] - game_pos[2];
    const float direction_length = std::sqrt(dx * dx + dy * dy + dz * dz);
    if (!(direction_length > 1e-4f) || !std::isfinite(direction_length)) return false;

    for (int i = 0; i < 3; ++i)
        if (!std::isfinite(player[i]) || !std::isfinite(focus[i])) return false;

    const float measured_eye_height = focus[1] - player[1];
    const float eye_height = measured_eye_height >= 2.0f && measured_eye_height <= 60.0f ? measured_eye_height : 12.0f;
    view.position[0] = player[0];
    view.position[1] = player[1] + eye_height;
    view.position[2] = player[2];

    constexpr float kLookDistance = 10.0f;
    view.target[0] = view.position[0] + dx / direction_length * kLookDistance;
    view.target[1] = view.position[1] + dy / direction_length * kLookDistance;
    view.target[2] = view.position[2] + dz / direction_length * kLookDistance;
    view.up[0] = 0.0f;
    view.up[1] = 1.0f;
    view.up[2] = 0.0f;
    return true;
}

} // namespace rbrew_flat_view
