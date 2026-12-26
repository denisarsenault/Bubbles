//
//  Shaders.metal
//  Bubbles
//
//  Author: Denis
//  Copyright © 2026 Denis Asrenault @ mybrightzone.org. All rights reserved.
//
//  Two SwiftUI stitchable shaders:
//   - sunsetClouds: a procedural, slowly drifting green-tinted sky (colorEffect)
//   - bubbles:      draws soap bubbles over whatever is below them (layerEffect),
//                   with lensing, thin-film iridescence, rim and specular highlights.
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - Noise helpers

static float hash21(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

static float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float fbm(float2 p, int octaves) {
    float value = 0.0;
    float amplitude = 0.5;
    const float2x2 m = float2x2(float2(1.6, 1.2), float2(-1.2, 1.6));
    for (int i = 0; i < octaves; i++) {
        value += amplitude * valueNoise(p);
        p = m * p;
        amplitude *= 0.5;
    }
    return value;
}

// MARK: - Sunset clouds background

[[ stitchable ]] half4 sunsetClouds(float2 position, half4 color, float2 size, float time, float speed) {
    float2 uv = position / size.y;                 // aspect-preserving
    float t = time * speed;

    // Gently domain-warped fbm gives puffy, drifting cloud shapes.
    float2 q = float2(fbm(uv * 1.7 + float2(0.0, t * 0.03), 3),
                      fbm(uv * 1.7 + float2(5.2, 1.3) - t * 0.025, 3));
    float2 p = uv * 2.6 + 1.1 * q + float2(t * 0.02, 0.0);
    float n = fbm(p, 6);

    // The sun sits just below the middle, behind the clouds.
    float2 sun = float2(0.5 * size.x / size.y, 0.62);
    float2 toSun = normalize(sun - uv + 1e-4);
    float glow = exp(-3.6 * length((uv - sun) * float2(1.4, 0.8)));

    // Cheap directional lighting: compare density with a sample nudged towards the sun.
    float n2 = fbm(p + toSun * 0.09, 4);
    float light = saturate((n - n2) * 6.0 + 0.45);
    float density = smoothstep(0.25, 0.40, n);

    float3 sky = mix(float3(0.08, 0.26, 0.20), float3(0.68, 0.95, 0.52), saturate(glow * 1.6));
    float3 shadow = mix(float3(0.04, 0.15, 0.11), float3(0.22, 0.42, 0.26), glow);
    float3 lit = mix(float3(0.60, 0.88, 0.70), float3(0.76, 0.96, 0.58), saturate(glow * 1.5));
    lit = mix(lit, float3(0.88, 1.00, 0.62), glow * glow);
    float3 cloud = mix(shadow, lit, light * (0.55 + 0.45 * smoothstep(0.36, 0.48, n)));

    float3 col = mix(sky, cloud, density);
    col += float3(0.65, 1.0, 0.55) * pow(glow, 3.0) * 0.35;

    // Vignette.
    float2 v = position / size - 0.5;
    col *= 1.0 - 0.45 * dot(v, v);

    return half4(half3(saturate(col)), 1.0h);
}

// MARK: - Bubbles

// data holds 5 floats per bubble: x, y, radius, phase, alpha (in view points).
[[ stitchable ]] half4 bubbles(float2 position,
                               SwiftUI::Layer layer,
                               float2 size,
                               float time,
                               device const float *data, int count,
                               float iridescence,
                               float refraction) {
    half4 background = layer.sample(position);

    // Find the bubble this pixel lies in (closest to that bubble's centre if several overlap).
    int hit = -1;
    float bestRho = 1.0;
    for (int i = 0; i + 4 < count; i += 5) {
        float r = data[i + 2];
        if (r < 0.5 || data[i + 4] <= 0.0) { continue; }
        float2 c = float2(data[i], data[i + 1]);
        float rho = length(position - c) / r;
        if (rho < bestRho) {
            bestRho = rho;
            hit = i;
        }
    }
    if (hit < 0) { return background; }

    float2 c     = float2(data[hit], data[hit + 1]);
    float  r     = data[hit + 2];
    float  phase = data[hit + 3];
    float  alpha = data[hit + 4];

    float2 d   = (position - c) / r;               // -1...1 inside the disc
    float  rho = length(d);
    float  z   = sqrt(max(0.0, 1.0 - rho * rho));  // sphere "height" / view cosine

    // Lensing: sample the sky through the bubble. refraction = 1 flips it like a glass marble.
    float2 samplePos = c + d * r * mix(1.0, -0.6, refraction) + d * r * 0.15 * (1.0 - z);
    float3 seen = float3(layer.sample(samplePos).rgb);

    // Thin-film thickness, swirling slowly and thinning towards the top (gravity drainage).
    float a = time * 0.35 + phase;
    float2x2 rot = float2x2(float2(cos(a), sin(a)), float2(-sin(a), cos(a)));
    float2 q = rot * (d * 1.4);
    float swirl = fbm(q * 0.9 + float2(phase, time * 0.12), 3);
    float thickness = 380.0 + 300.0 * (swirl - 0.5) + 120.0 * d.y;   // nanometres

    float n = 1.33;
    float cosT = sqrt(max(0.0, 1.0 - (1.0 - z * z) / (n * n)));
    float3 lambda = float3(650.0, 532.0, 450.0);
    float3 film = 0.5 + 0.5 * cos(4.0 * M_PI_F * n * thickness * cosT / lambda);
    film = mix(float3(dot(film, float3(0.333))), film, 1.1);           // slightly more saturated

    float edge = pow(1.0 - z, 1.5);
    float strength = iridescence * (0.30 + 0.70 * edge);

    float3 col = seen * 0.92;
    col = mix(col, col * (0.6 + film * 0.8), 0.3 * iridescence);      // tinted transmission
    col += film * strength * 0.35;                                     // reflected film colour

    // Rim.
    float rim = smoothstep(0.78, 1.0, rho);
    float3 rimShadow = float3(0.10, 0.45, 0.22);                       // green rim shadow
    col = mix(col, col * 0.55 + rimShadow * 0.35 + film * 0.30, rim * 0.70);

    // Specular highlights: a soft window reflection top-left and a smaller one bottom-right.
    float2 h1 = (d - float2(-0.36, -0.42)) * float2(1.0, 1.7);
    float spec1 = exp(-dot(h1, h1) * 22.0);
    float2 h2 = (d - float2(0.42, 0.48)) * float2(1.6, 1.0);
    float spec2 = exp(-dot(h2, h2) * 55.0);
    float3 highlightColor = float3(0.70, 1.00, 0.72);                  // green highlights
    col += highlightColor * (spec1 * 0.85 + spec2 * 0.30);

    // Anti-aliased edge and pop fade.
    float aa = saturate((1.0 - rho) * r / 1.2) * alpha;
    float3 outColor = mix(float3(background.rgb), saturate(col), aa);
    return half4(half3(outColor), 1.0h);
}
