"""Independent test-only 029 GPU shader oracle, derived from pinned original.

Unlike production's removal of the kernel and call, retain the call and replace
its implementation with one full-resolution linear tap. No production generator
or production shader text is imported. A zero-radius spatial filter is identity.
"""
import hashlib


def reference_shader(original, dark80=True):
    if hashlib.sha256(original.encode()).hexdigest() != '608b0a6dd118a035c72c84009b56233d69e42b3020e95e9b184e72bf250db3fd':
        raise ValueError('reference requires original immutable shader')
    start = original.index('static float3 glassHalfResBackdrop(')
    end = original.index('\n}\n', start) + 3
    header = original[start:original.index('{', start)]
    identity = '''{
    constexpr sampler fullResolution(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    return float3(t.sample(fullResolution, uv).rgb);
}
'''
    source = original[:start] + header + identity + original[end:]
    if not dark80:
        return source  # Negative-control library for the native dark-band gate.
    # Handwritten independent 1.8x attenuation oracle, no production import.
    source = source.replace('float3 lowered = min(glassFace(halfBack, params), halfBack);',
        'float3 lowered = halfBack - 1.8 * (halfBack - min(glassFace(halfBack, params), halfBack));')
    source = source.replace('params.glassShadow.x * clamp(ring, 0.0, 1.0)',
                            '(1.8 * params.glassShadow.x) * clamp(ring, 0.0, 1.0)')
    source = source.replace('glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y)',
                            'glassDropShadow(dropD, params.glassShadow.z, 1.8 * params.glassShadow.y)')
    return source
