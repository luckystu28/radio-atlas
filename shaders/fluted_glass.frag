#version 460 core
#include <flutter/runtime_effect.glsl>

// Fluted / ribbed glass over a vertical gradient.
//
// Vertical ridges are displaced sideways by one shared, slowly drifting wave.
// Each ridge is shaded as a glass cylinder: a highlight stripe toward the
// light, a darker far edge and a deep groove between neighbouring ridges.

precision highp float;

uniform vec2 uSize;        // 0,1  canvas size in logical pixels
uniform float uTime;       // 2    animation phase, radians
uniform float uRidge;      // 3    ridge width in logical pixels
uniform float uAmplitude;  // 4    wave displacement in ridge widths
uniform float uDpr;        // 5    device pixel ratio (for anti-aliasing)
uniform float uHighlight;  // 6    highlight strength
uniform float uGroove;     // 7    groove strength
uniform float uCount;      // 8    number of gradient stops
uniform vec3 uHi;          // 9..11
uniform vec3 uLo;          // 12..14
uniform vec3 uStops[16];   // 15..

out vec4 fragColor;

vec3 gradient(float t) {
    t = clamp(t, 0.0, 1.0);
    float x = t * (uCount - 1.0);
    vec3 c = uStops[0];
    for (int i = 0; i < 15; i++) {
        if (float(i) >= uCount - 1.0) break;
        float f = clamp(x - float(i), 0.0, 1.0);
        // smooth blend between stops
        f = f * f * (3.0 - 2.0 * f);
        c = mix(c, mix(uStops[i], uStops[i + 1], f), step(float(i), x) * step(x, float(i) + 1.0));
    }
    return c;
}

void main() {
    vec2 p = FlutterFragCoord().xy;
    float y = p.y / max(uSize.y, 1.0);

    // Shared wave: a main S-curve plus a smaller counter-swell.
    // Scale with the canvas aspect so wide, short headers still show the S
    // curve, and tall screens get the reference's pronounced bend.
    float aspect = clamp(uSize.y / max(uSize.x, 1.0), 0.35, 2.4);
    float amp = uAmplitude * (1.0 + 0.7 * aspect);
    float disp = amp * sin(6.2831853 * y * 1.35 + 0.9 + uTime)
               + 0.32 * amp * sin(6.2831853 * y * 2.7 - 0.4 + 0.5 * uTime);
    // Gentle sideways drift of the whole field.
    disp += 0.15 * sin(uTime * 0.7);

    float u = p.x / uRidge + disp;
    float f = fract(u);
    float s = 2.0 * f - 1.0;

    float nx = s;
    float nz = sqrt(max(1.0 - s * s, 0.02));

    // Diffuse light from the upper left.
    float lam = clamp(-nx * 0.75 + nz * 0.66, 0.0, 1.0);
    float shade = 0.42 + 0.70 * lam;

    vec3 base = gradient(y);
    vec3 col = base * shade;

    float lum = dot(base, vec3(0.299, 0.587, 0.114));

    // Specular stripe.
    vec2 h = normalize(vec2(-0.6, 1.8));
    float spec = pow(clamp(nx * h.x + nz * h.y, 0.0, 1.0), 10.0);
    vec3 hiCol = mix(base, uHi, 0.5);
    float strength = (1.0 - 0.25 * lum) * uHighlight;
    col = mix(col, hiCol, clamp(spec * strength, 0.0, 1.0));

    // Dark grooves between ridges, anti-aliased.
    float groove = pow(clamp((abs(s) - 0.45) / 0.55, 0.0, 1.0), 1.5);
    col = mix(col, col * uLo * 0.9, groove * 0.72 * uGroove);

    // Soft rim reflection on the right side of each ridge.
    float rim = exp(-pow((f - 0.80) / 0.07, 2.0));
    col = mix(col, hiCol, rim * 0.22 * (0.4 + 0.6 * lum) * uHighlight);

    // Slight frosted softening of contrast.
    // deepen saturation slightly
    float g = dot(col, vec3(0.299, 0.587, 0.114));
    col = mix(vec3(g), col, 1.28);
    col *= 0.94;

    // Keep the theme gradient and retain only a soft trace of the ridges.
    col = mix(base, col, 0.18);

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
