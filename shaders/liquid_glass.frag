#version 320 es

// CourseLens Apple Liquid Glass Impeller Runtime Fragment Shader (HIG refined).
// Composed over a downsampled Gaussian-blurred backdrop via ui.ImageFilter.shader:
// - Smooth rounded-rect / pill SDF with refined narrow bezel lensing (center crisp)
// - Subtle optical vibrancy boost so dark/light glass stays lively, never muddy grey
// - Crisp 1.0–1.5px directional Fresnel rim catchlight (overhead-left key + soft bounce)
// - Ultra-subtle chromatic dispersion along curved rim only
// - Interactive touch luminous bloom
// - Premultiplied alpha invariant preserved for macOS translucent windows

#include <flutter/runtime_effect.glsl>

// Required by Flutter ui.ImageFilter.shader:
uniform vec2 u_size;
uniform sampler2D u_texture;

// Optical parameters (float uniform indices start at 2):
uniform float u_corner_ratio;        // 2: corner radius / (min(w, h) * 0.5), in [0, 1]
uniform float u_refraction_strength; // 3: bezel edge refraction strength, e.g. 0.0..0.30
uniform float u_chromatic_strength;  // 4: chromatic dispersion intensity, e.g. 0.0..0.45
uniform float u_specular_intensity;  // 5: Fresnel rim & sheen strength, e.g. 0.0..1.0
uniform float u_is_dark;             // 6: 0.0 = light appearance, 1.0 = dark appearance
uniform vec4 u_tint_color;           // 7..10: straight RGBA adaptive glass tint
uniform vec2 u_press_pos;            // 11..12: normalized interactive press position [0, 1]
uniform float u_press_intensity;     // 13: animated interactive press glow [0, 1]

out vec4 fragColor;

float sdRoundedBox(vec2 p, vec2 halfSize, float radius) {
  vec2 q = abs(p) - halfSize + vec2(radius);
  return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

vec2 toTextureUv(vec2 uv) {
  vec2 clamped = clamp(uv, vec2(0.002), vec2(0.998));
#ifdef IMPELLER_TARGET_OPENGLES
  clamped.y = 1.0 - clamped.y;
#endif
  return clamped;
}

// Gentle optical saturation lift matching Apple UIVisualEffect vibrancy.
vec3 applyVibrancy(vec3 rgb, float boost) {
  float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
  return clamp(mix(vec3(luma), rgb, 1.0 + boost), 0.0, 1.0);
}

void main() {
  vec2 size = max(u_size, vec2(1.0));
  vec2 fragPx = FlutterFragCoord().xy;
  vec2 uv = fragPx / size;

  vec2 halfSize = size * 0.5;
  vec2 centered = fragPx - halfSize;
  float minHalf = max(min(halfSize.x, halfSize.y), 1.0);
  float cornerRadius = clamp(u_corner_ratio, 0.0, 1.0) * minHalf;

  float sdf = sdRoundedBox(centered, halfSize, cornerRadius);
  float eps = clamp(minHalf * 0.03, 0.85, 2.0);
  vec2 grad = vec2(
    sdRoundedBox(centered + vec2(eps, 0.0), halfSize, cornerRadius) -
      sdRoundedBox(centered - vec2(eps, 0.0), halfSize, cornerRadius),
    sdRoundedBox(centered + vec2(0.0, eps), halfSize, cornerRadius) -
      sdRoundedBox(centered - vec2(0.0, eps), halfSize, cornerRadius)
  );
  float gradLen = length(grad);
  vec2 normal2d = gradLen > 1e-4 ? (grad / gradLen) : vec2(0.0, -1.0);

  // Tighter, more optical bezel band keeps interior typography crystal sharp.
  float edgeDist = max(-sdf, 0.0);
  float bezelWidth = clamp(minHalf * 0.28, 6.0, minHalf * 0.62);
  float bezelT = clamp(1.0 - edgeDist / max(bezelWidth, 1.0), 0.0, 1.0);
  float lensCurve = bezelT * bezelT * (3.0 - 2.0 * bezelT);
  float rimSharp = pow(bezelT, 3.6);

  float pressStrength = clamp(u_press_intensity, 0.0, 1.0);
  vec2 aspectScale = size / max(size.x, size.y);
  vec2 pressDelta = (uv - clamp(u_press_pos, vec2(0.0), vec2(1.0))) * aspectScale;
  float pressGlow = exp(-dot(pressDelta, pressDelta) * 12.0) * pressStrength;

  // Convex glass rim refraction focused near the curved lip.
  float refractMag =
    u_refraction_strength * (1.0 + 0.16 * pressStrength) * lensCurve * bezelWidth;
  vec2 refractUvOffset = (-normal2d * refractMag) / size;

  // Ultra-subtle prismatic edge dispersion (never muddy or rainbow-heavy).
  float chromaPx = u_chromatic_strength * rimSharp * clamp(minHalf * 0.055, 0.8, 2.8);
  vec2 chromaOffset = (normal2d * chromaPx) / size;

  vec2 uvG = toTextureUv(uv + refractUvOffset);
  vec2 uvR = toTextureUv(uv + refractUvOffset + chromaOffset);
  vec2 uvB = toTextureUv(uv + refractUvOffset - chromaOffset);

  vec4 sampleG = texture(u_texture, uvG);
  float sampleR = texture(u_texture, uvR).r;
  float sampleB = texture(u_texture, uvB).b;
  vec4 refractedBg = vec4(sampleR, sampleG.g, sampleB, sampleG.a);

  float darkMix = clamp(u_is_dark, 0.0, 1.0);
  if (refractedBg.a > 0.001) {
    vec3 straightBg = refractedBg.rgb / refractedBg.a;
    straightBg = applyVibrancy(straightBg, mix(0.14, 0.18, darkMix));
    refractedBg.rgb = straightBg * refractedBg.a;
  }

  // 3D curved bezel normal for crisp Apple Fresnel catchlights.
  float tilt = lensCurve * 0.84;
  vec3 normal3d = normalize(vec3(normal2d * tilt, sqrt(max(1.0 - tilt * tilt, 0.08))));
  float fresnel = pow(1.0 - clamp(normal3d.z, 0.0, 1.0), 2.8);

  vec3 keyLight = normalize(vec3(-0.36, -0.82, 0.45));
  vec3 bounceLight = normalize(vec3(0.42, 0.76, 0.50));
  float keySpec = pow(max(dot(normal3d, keyLight), 0.0), 3.6);
  float bounceSpec = pow(max(dot(normal3d, bounceLight), 0.0), 4.0);

  // Delicate 1.0–1.8px hairline rim highlight along the curved edge.
  float hairlineWidth = clamp(minHalf * 0.045, 1.1, 2.2);
  float hairlineBand = 1.0 - smoothstep(0.0, hairlineWidth, edgeDist);

  float specScale = clamp(u_specular_intensity, 0.0, 1.2);
  vec3 coolRim = mix(vec3(1.0, 1.0, 1.0), vec3(0.94, 0.96, 1.0), darkMix);
  vec3 warmBounce = mix(vec3(0.96, 0.98, 1.0), vec3(0.84, 0.89, 0.98), darkMix);

  vec3 rimGlow =
    coolRim * (hairlineBand * (0.22 * keySpec + 0.08) + fresnel * keySpec * 0.14) +
    warmBounce * (hairlineBand * bounceSpec * 0.10);

  vec3 prismaticRim = vec3(
    rimSharp * keySpec * 0.035,
    rimSharp * keySpec * 0.015,
    rimSharp * bounceSpec * 0.045
  ) * u_chromatic_strength;

  vec3 pressLight = coolRim * (pressGlow * mix(0.22, 0.16, darkMix));
  vec3 specularTotal =
    (rimGlow + prismaticRim) * specScale * mix(0.95, 0.62, darkMix) + pressLight;

  // Premultiplied source-over compositing.
  float tintAlpha = clamp(u_tint_color.a, 0.0, 1.0);
  vec4 tintPremul = vec4(u_tint_color.rgb * tintAlpha, tintAlpha);
  vec4 composed = tintPremul + refractedBg * (1.0 - tintPremul.a);

  float specLuminance = clamp(
    max(max(specularTotal.r, specularTotal.g), specularTotal.b),
    0.0,
    1.0
  );
  composed.a = clamp(composed.a + specLuminance * (1.0 - composed.a), 0.0, 1.0);
  composed.rgb = clamp(composed.rgb + specularTotal * composed.a, 0.0, composed.a);

  fragColor = composed;
}
