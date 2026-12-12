/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// A thin, even outline around a picture in its own shape (see HoverOutline.qml): the pixels
// just outside what is drawn, up to "thickness" from its edge, in one colour.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    vec4 color;
    vec2 texel;         // one pixel, in texture coordinates
    float thickness;    // in pixels
    float qt_Opacity;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    float inside = texture(source, qt_TexCoord0).a;
    float near = 0.0;
    // the most of the picture within "thickness" around: all ways, at the full and at half that distance
    for (int i = 0; i < 24; ++i) {
        float angle = float(i) * 6.2831853 / 24.0;
        vec2 way = vec2(cos(angle), sin(angle)) * texel;
        near = max(near, texture(source, qt_TexCoord0 + way * thickness).a);
        near = max(near, texture(source, qt_TexCoord0 + way * thickness * 0.5).a);
    }
    float edge = clamp(near - inside, 0.0, 1.0);
    // (the colour comes with its transparency already multiplied in)
    fragColor = color * edge * qt_Opacity;
}
