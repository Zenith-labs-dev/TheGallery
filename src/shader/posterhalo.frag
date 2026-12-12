/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// A soft halo around a box with rounded corners (see PosterHalo.qml): strongest right at the
// edge, the same on all sides, gone at "reach" from it.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    vec4 color;
    vec2 area;          // the size of what is drawn: the box with "reach" around it
    float reach;
    float reachAbove;
    float reachBelow;
    float cornerRadius;
    float qt_Opacity;
};
void main() {
    vec2 fromMiddle = qt_TexCoord0 * area - area / 2.0;
    vec2 past = max(abs(fromMiddle) - (area / 2.0 - reach - cornerRadius), 0.0);
    float around = length(past);
    float distance = max(around - cornerRadius, 0.0);
    // how much of the way out goes up or down: there it can be shorter than at the sides
    float upright = around > 0.0 ? past.y * past.y / (around * around) : 0.0;
    float end = mix(reach, fromMiddle.y < 0.0 ? reachAbove : reachBelow, upright);
    float light = pow(clamp(1.0 - distance / max(end, 0.01), 0.0, 1.0), 1.8);
    // (the colour comes with its transparency already multiplied in)
    fragColor = color * light * qt_Opacity;
}
