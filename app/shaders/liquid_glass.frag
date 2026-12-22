#version 460 core
// Liquid glass backdrop: refracts the (already blurred) content near the rim of
// a rounded rectangle, with slight chromatic dispersion and a specular edge.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;      // size of the backdrop texture (set by the engine)
uniform vec4 uRect;      // widget rect in physical pixels: x, y, width, height
uniform float uRadius;   // corner radius, physical pixels
uniform float uBevel;    // width of the curved rim, physical pixels
uniform float uStrength; // maximum refraction offset, physical pixels
uniform sampler2D uTexture;

out vec4 fragColor;

float roundRect(vec2 p, vec2 halfSize, float radius) {
    vec2 q = abs(p) - halfSize + radius;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}

vec4 backdrop(vec2 pixel) {
    vec2 uv = clamp(pixel / uSize, vec2(0.0), vec2(1.0));
#ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
#endif
    return texture(uTexture, uv);
}

void main() {
    vec2 frag = FlutterFragCoord().xy;
    // Some backends hand the shader a texture cropped to the widget itself.
    bool cropped = abs(uSize.x - uRect.z) < 2.0 && abs(uSize.y - uRect.w) < 2.0;
    vec2 origin = cropped ? vec2(0.0) : uRect.xy;
    vec2 halfSize = uRect.zw * 0.5;
    vec2 p = frag - origin - halfSize;
    float radius = min(uRadius, min(halfSize.x, halfSize.y));

    float d = roundRect(p, halfSize, radius);
    vec2 gradient = vec2(
        roundRect(p + vec2(1.0, 0.0), halfSize, radius) - roundRect(p - vec2(1.0, 0.0), halfSize, radius),
        roundRect(p + vec2(0.0, 1.0), halfSize, radius) - roundRect(p - vec2(0.0, 1.0), halfSize, radius));
    vec2 normal = length(gradient) > 0.0001 ? normalize(gradient) : vec2(0.0);

    // 0 in the flat middle, 1 at the very edge: a convex lens profile.
    float edge = clamp(1.0 + d / max(uBevel, 1.0), 0.0, 1.0);
    float bend = edge * edge * edge;
    vec2 offset = -normal * bend * uStrength;

    vec4 color = backdrop(frag + offset);
    color.r = backdrop(frag + offset * 1.18).r;
    color.b = backdrop(frag + offset * 0.82).b;

    // Saturation boost, then light catching the rim from the top left.
    float luma = dot(color.rgb, vec3(0.2126, 0.7152, 0.0722));
    color.rgb = mix(vec3(luma), color.rgb, 1.35);
    float facing = abs(dot(normal, normalize(vec2(-0.55, -0.83))));
    float rim = smoothstep(-3.0, 0.0, d);
    color.rgb += rim * (0.10 + 0.32 * facing * facing) + bend * 0.05;

    fragColor = color;
}
