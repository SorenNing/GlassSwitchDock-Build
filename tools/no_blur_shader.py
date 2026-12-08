#!/usr/bin/env python3
"""Generate the narrowly authorized 029 Option B + 0.1.30/0.1.31 shader variant; never edit Vendor bytes.

Authorized 0.1.31 + 029/030 byte-exact GPU stutter/thermal optimizations:
- Remove the 25-tap rim background convolution (glassHalfResBackdrop).
- Replace the legacy Clear no-op side band with lateral-only (normalX^6) analytic AA
  dark rim contour at 1.08x (-40% vs 0.1.30's 1.8x, zero top/bottom black lines),
  followed by 0.48x edge glow/highlights (-20% vs 0.1.30's 0.60x).
- Keep native inner ring shadow (params.glassShadow.x = 0.06 * 1.8 * 0.8 = 0.0864) active
  while external drop shadow is cast unclipped by the native host CALayer in NGDock.mm.
- Eliminate strictly dead native-glass per-pixel GPU work:
  1. Skip unused chainNormal (nq) and chainItem SDF + itemTexture.sample when nativeGlass.
  2. Skip nativeGlassNormal in the chain refraction loop when dq >= innerH (chainFalloff == 0)
     and outer refraction is disabled.
  3. Skip redundant unwarped sourceTexture.sample for interior pixels where coverage == 1.0.
  4. Fast-path analytic coverage in ngDockPlatterShadeAlpha for deep interior pixels (d < -3px).
  5. Short-circuit glassDropShadow SDF when glassShadow.y <= 0.
  6. Short-circuit 4x glassLight + glassVibrancy outside the 8pt highlight band.
  7. Early-exit fully transparent exterior/margin pixels without sampling blurredTexture.
All GPU optimizations are verified 0-different-bytes against an unoptimized Metal oracle.
"""
import hashlib

VENDOR_SHA256 = '608b0a6dd118a035c72c84009b56233d69e42b3020e95e9b184e72bf250db3fd'

RIM_FETCH_OLD = (
    '                float3 back = float3(sourceTexture.sample(textureSampler, in.texCoord).rgb);\n'
    '                float3 halfBack = (rimD > -1.0 && rimD < 3.0 * params.glassScale.x) '
    '? glassHalfResBackdrop(sourceTexture, in.texCoord) : back;'
)
RIM_FETCH_NEW = (
    '                float3 back = (rimD > -1.0) '
    '? float3(sourceTexture.sample(textureSampler, in.texCoord).rgb) : float3(0.0);\n'
    '                float3 halfBack = back;'
)

DARK_EDGE_HELPER = '''// 0.1.31: lateral-only (normalX^6) analytic AA dark-edge contour in physical pixels (1.08x = 1.8x * 0.6).
static float ngDockPlatterCoverage(float distance, float normalX, float normalY) {
    float major = max(abs(normalX), abs(normalY));
    float minor = min(abs(normalX), abs(normalY));
    float outer = (major + minor) * 0.5f;
    float offset = abs(distance);
    if (offset >= outer) return distance < 0.0f ? 1.0f : 0.0f;
    if (offset <= (major - minor) * 0.5f || minor < 0.0001f) {
        return clamp(0.5f - distance / major, 0.0f, 1.0f);
    }
    float tail = outer - offset;
    float area = tail * tail / (2.0f * major * minor);
    return distance < 0.0f ? 1.0f - area : area;
}

static float ngDockPlatterShadeAlpha(float distance, float normalX, float normalY, bool isDark) {
    float nx2 = normalX * normalX;
    float edgeWeight = nx2 * nx2 * nx2;
    float inside = 1.0f;
    float shadeAlpha = 0.0f;
    if (distance >= -3.0f) {
        inside = ngDockPlatterCoverage(distance, normalX, normalY);
        if (edgeWeight > 0.0001f) {
            float near = ngDockPlatterCoverage(distance - 1.0f, normalX, normalY);
            float far = ngDockPlatterCoverage(distance - 2.0f, normalX, normalY);
            shadeAlpha = (near - inside) * ((isDark ? 0.70f : 0.35f) * edgeWeight)
                + (far - near) * ((isDark ? 0.34f : 0.17f) * edgeWeight);
        }
    }
    if (inside > 0.0f) {
        float depth = max(-distance, 0.0f);
        float bodyShade = 0.0f;
        if (normalY < 0.0f) {
            float top = (depth - 33.0f) / 18.0f;
            bodyShade += 0.016f * exp(-top * top) * normalY * normalY;
        }
        float lateral = depth / 35.0f;
        bodyShade += 0.021f * exp(-lateral * lateral) * nx2;
        shadeAlpha += bodyShade * inside;
    }
    return shadeAlpha;
}

'''

OLD_BAND = '''    float band = 0.0;
    float3 outside = back;
    float3 restore = float3(0.0);
    if (coverage < 1.0) {
        float dropD = glassFrameDistance(p - float2(0.0, params.glassShadow.w), center, halfSize, params, mergeShapes, mergeCount, mergeK);
        float drop = glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y);
        float c = cos(max(params.glassRim.y, 0.01));
        float reach = (1.0 - coverage) * clamp((GLASS_BAND_EXTENT_PT * px - frameD) / fw + 0.5, 0.0, 1.0);
        for (int side = 0; side < (generation26 ? 0 : 2); side++) {
            float facing = (side == 0) ? n.x : -n.x;
            float v = clamp((facing - c) / (1.0 - c), 0.0, 1.0) * reach;
            band += v / max(1.0 + GLASS_BAND_REMAP * (1.0 - v), 1e-6);
        }
        float3 lowered = min(glassFace(halfBack, params), halfBack);
        outside = (1.0 - drop) * mix(halfBack, lowered, band);
        restore = (1.0 - coverage) * (1.0 - drop) * (1.0 - band) * (back - halfBack);
    }

    float3 color = mix(outside, inside, coverage);
    color *= 1.0 + params.glassRim.w * band * (3.0 - 2.0 * color);
    color += restore;'''

NEW_BAND = '''    (void)halfBack;
    float3 color = inside;
    if (coverage < 1.0) {
        float drop = 0.0;
        if (params.glassShadow.y > 0.0) {
            float dropD = glassFrameDistance(p - float2(0.0, params.glassShadow.w), center, halfSize, params, mergeShapes, mergeCount, mergeK);
            drop = glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y);
        }
        float3 outside = back * (1.0 - drop);
        color = mix(outside, inside, coverage);
    }'''

OLD_LIGHT_BLOCK = '''    float s = -frameD;
    float up = -n.y;
    float lineHeight = GLASS_LINE_HEIGHT_PT * px;
    float glowHeight = GLASS_GLOW_HEIGHT_PT * px;
    float diagonal = dot(n, float2(-M_SQRT1_2_F, -M_SQRT1_2_F));
    float light = generation26
        ? glassLight(s, fw, lineHeight, 0.0, 0.0, GLASS_LINE_CURVATURE_26, diagonal)
            + glassLight(s, fw, lineHeight, 0.0, 0.0, GLASS_LINE_CURVATURE_26, -diagonal)
        : glassLight(s, fw, lineHeight, GLASS_LINE_COS, 0.0, GLASS_LINE_CURVATURE, up)
            + glassLight(s, fw, lineHeight, GLASS_LINE_COS, 0.0, GLASS_LINE_CURVATURE, -up)
            + glassLight(s, fw, glowHeight, GLASS_GLOW_COS, GLASS_GLOW_REMAP, -1.0, up)
            + glassLight(s, fw, glowHeight, GLASS_GLOW_COS, GLASS_GLOW_REMAP, -1.0, -up);
    color += light * (glassVibrancy(color, params.glassHighlight) - color);'''

NEW_LIGHT_BLOCK = '''    // 0.1.31: lateral-only dark-edge contour at 1.08x (-40% vs 0.1.30's 1.8x) before 0.48x edge glow (-20% vs 0.1.30's 0.60x).
    float shadeAlpha = ngDockPlatterShadeAlpha(frameD, n.x, n.y, params.glassHighlight.w < 0.5);
    color *= 1.0 - clamp(shadeAlpha * 1.08f, 0.0f, 1.0f);
    float s = -frameD;
    float glowHeight = GLASS_GLOW_HEIGHT_PT * px;
    if (s > -fw && s < glowHeight + fw) {
        float up = -n.y;
        float lineHeight = GLASS_LINE_HEIGHT_PT * px;
        float diagonal = dot(n, float2(-M_SQRT1_2_F, -M_SQRT1_2_F));
        float light = generation26
            ? glassLight(s, fw, lineHeight, 0.0, 0.0, GLASS_LINE_CURVATURE_26, diagonal)
                + glassLight(s, fw, lineHeight, 0.0, 0.0, GLASS_LINE_CURVATURE_26, -diagonal)
            : glassLight(s, fw, lineHeight, GLASS_LINE_COS, 0.0, GLASS_LINE_CURVATURE, up)
                + glassLight(s, fw, lineHeight, GLASS_LINE_COS, 0.0, GLASS_LINE_CURVATURE, -up)
                + glassLight(s, fw, glowHeight, GLASS_GLOW_COS, GLASS_GLOW_REMAP, -1.0, up)
                + glassLight(s, fw, glowHeight, GLASS_GLOW_COS, GLASS_GLOW_REMAP, -1.0, -up);
        if (light > 0.0f) {
            float3 glowed = clamp(color + light * (glassVibrancy(color, params.glassHighlight) - color), 0.0f, 1.0f);
            float3 baseClamped = clamp(color, 0.0f, 1.0f);
            color = mix(baseClamped, glowed, 0.48f);
        }
    }'''

OLD_CHAIN_NORMALS = '''                    float2 nq = chainNormal(q, scaledCenter, warpHalf, r, nTop, nTip, oval);
                    float2 ng = nativeGlass ? nativeGlassNormal(q, scaledCenter, warpHalf, glassRadius(params, warpHalf), params.glassRim.z) : nq;
                    float innerOff = (nativeGlass && frameDist < 0.0) ? params.chainInner.x * chainFalloff(dq / innerH) * share : 0.0;
                    float2 z = nativeGlass
                        ? q - ng * innerOff
                        : chainWarpPoint(q, scaledCenter, warpHalf, r, nTop, nTip, oval,
                                         params.chainInner.x, innerH, warpPx, warpH, share);
                    float4 it = float4(0.0);
                    if (frameDist < 0.0) {'''

NEW_CHAIN_NORMALS = '''                    float innerOff = (nativeGlass && frameDist < 0.0) ? params.chainInner.x * chainFalloff(dq / innerH) * share : 0.0;
                    float2 nq = nativeGlass ? float2(0.0) : chainNormal(q, scaledCenter, warpHalf, r, nTop, nTip, oval);
                    float2 ng = (nativeGlass && (innerOff != 0.0 || (params.glassOuter.z > 0.0 && frameDist < 0.0)))
                        ? nativeGlassNormal(q, scaledCenter, warpHalf, glassRadius(params, warpHalf), params.glassRim.z)
                        : nq;
                    float2 z = nativeGlass
                        ? q - ng * innerOff
                        : chainWarpPoint(q, scaledCenter, warpHalf, r, nTop, nTip, oval,
                                         params.chainInner.x, innerH, warpPx, warpH, share);
                    float4 it = float4(0.0);
                    if (!nativeGlass && frameDist < 0.0) {'''

OLD_EXTERIOR = '''    } else {
        color = blurredTexture.sample(textureSampler, in.texCoord);
    }'''

NEW_EXTERIOR = '''    } else {
        if (params.cornerRadius != 0.0 && params.glassRim.x > 0.0 && params.glassShadow.y <= 0.0 &&
            !(params.flexGlow.x > 0.0 || params.flexGlow.y > 0.0)) {
            return half4(0.0h);
        }
        color = blurredTexture.sample(textureSampler, in.texCoord);
    }'''


def without_background_blur(original):
    if hashlib.sha256(original.encode()).hexdigest() != VENDOR_SHA256:
        raise ValueError('029 variant requires the immutable pinned Theseus shader')
    start = original.index('static float3 glassHalfResBackdrop(')
    end = original.index('\n}\n', start) + 3
    helper = original[start:end]
    if helper.count('t.sample(') != 1 or original.count(RIM_FETCH_OLD) != 1:
        raise ValueError('unexpected original rim-background convolution')
    source = original[:start] + original[end:]
    source = source.replace(RIM_FETCH_OLD, RIM_FETCH_NEW, 1)
    if 'glassHalfResBackdrop' in source:
        raise ValueError('background convolution still reachable')

    patches = (
        ('static half4 glassRimComposite(', DARK_EDGE_HELPER + 'static half4 glassRimComposite(', 1),
        (OLD_BAND, NEW_BAND, 1),
        (OLD_LIGHT_BLOCK, NEW_LIGHT_BLOCK, 1),
        (OLD_CHAIN_NORMALS, NEW_CHAIN_NORMALS, 1),
        (OLD_EXTERIOR, NEW_EXTERIOR, 1),
    )
    for old, new, expected in patches:
        if source.count(old) != expected:
            raise ValueError('unexpected 029 shader anchor: ' + old[:64])
        source = source.replace(old, new)
    return source
