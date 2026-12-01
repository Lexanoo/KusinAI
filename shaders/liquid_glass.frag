// Liquid glass: a clear rounded pane that bends what's behind it near its edge (like a thick lens),
// splits the colours there into a faint rainbow, and catches the light along its rim.
//
// Used as a BackdropFilter (ui.ImageFilter.shader): the engine fills uSize and uTexture with the
// backdrop; the pane's rectangle and look come from Dart (lib/widgets/glass.dart).

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;          // set by the engine: size of the backdrop, in pixels
uniform vec4 uRect;          // the pane: left, top, width, height (same pixels as FlutterFragCoord)
uniform float uRadius;       // corner radius
uniform float uBand;         // how far in from the edge the glass bends
uniform float uStrength;     // how far the edge pulls the picture
uniform float uDispersion;   // rainbow split at the edge (0 = none)
uniform float uFrost;        // 0..1 milky tint toward white
uniform float uDark;         // 1 in dark mode (softer highlights)
uniform float uSoften;       // blur radius in the middle, behind the labels (the edge stays sharp)

uniform sampler2D uTexture;

out vec4 fragColor;

// Signed distance to a rounded rectangle centred at the origin (negative inside).
float roundedBox(vec2 p, vec2 hs, float r) {
  vec2 q = abs(p) - hs + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec3 sampleAt(vec2 px) {
  return texture(uTexture, clamp(px / uSize, vec2(0.0), vec2(1.0))).rgb;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 hs = uRect.zw * 0.5;
  vec2 p = frag - (uRect.xy + hs);
  float r = min(uRadius, min(hs.x, hs.y));
  float d = roundedBox(p, hs, r);

  // Outside the pane: the backdrop as it is (the widget clips to the pane anyway)
  if (d > 0.5) {
    fragColor = vec4(sampleAt(frag), 1.0);
    return;
  }

  // Outward normal of the edge, from the distance field
  const vec2 e = vec2(1.0, 0.0);
  vec2 n = vec2(
    roundedBox(p + e.xy, hs, r) - roundedBox(p - e.xy, hs, r),
    roundedBox(p + e.yx, hs, r) - roundedBox(p - e.yx, hs, r));
  float nl = length(n);
  n = nl > 0.0001 ? n / nl : vec2(0.0);

  // 0 at the rim, 1 once we're a band's width inside: the lens only bends near the edge
  float depth = clamp(-d / uBand, 0.0, 1.0);
  float bend = (1.0 - depth) * (1.0 - depth);

  // Pull the picture from just outside the pane in toward the rim, like the curved edge of glass
  vec2 offset = n * bend * uStrength;

  // Rainbow at the edge: red, green and blue bend by slightly different amounts
  vec3 col = vec3(
    sampleAt(frag + offset * (1.0 + uDispersion)).r,
    sampleAt(frag + offset).g,
    sampleAt(frag + offset * (1.0 - uDispersion)).b);

  // Softened in the middle so the labels on top stay readable; the bent edge stays crisp
  if (depth > 0.0 && uSoften > 0.0) {
    // Two rings of 8 samples (plus the centre), each ring turned against the other, so it reads as
    // a smooth blur instead of ghost copies
    vec3 soft = sampleAt(frag) * 2.0;
    float total = 2.0;
    for (int ring = 1; ring <= 2; ring++) {
      float radius = uSoften * float(ring) * 0.5;
      float turn = float(ring) * 0.3927; // 22.5 degrees
      float w = 3.0 - float(ring);       // the inner ring counts more
      for (int k = 0; k < 8; k++) {
        float a = turn + float(k) * 0.7854; // 45 degrees apart
        soft += sampleAt(frag + vec2(cos(a), sin(a)) * radius) * w;
        total += w;
      }
    }
    soft /= total;
    col = mix(col, soft, smoothstep(0.0, 1.0, depth));
  }

  // A little milky, so labels on top stay readable over busy photos
  col = mix(col, vec3(1.0), uFrost);

  // Light catching the rim: brightest along the top-left, a thin line all round
  float rim = 1.0 - smoothstep(0.0, 2.5, -d);
  float lit = clamp(dot(n, normalize(vec2(-0.45, -0.9))), 0.0, 1.0);
  float glow = rim * (0.18 + 0.55 * lit) + bend * 0.06 * lit;
  col += glow * mix(1.0, 0.6, uDark);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
