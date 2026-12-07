#!/usr/bin/env python3
"""Generate the narrowly authorized 029 shader variant; never edit Vendor bytes."""
import hashlib

VENDOR_SHA256 = '608b0a6dd118a035c72c84009b56233d69e42b3020e95e9b184e72bf250db3fd'
RIM_CALL = 'float3 halfBack = (rimD > -1.0 && rimD < 3.0 * params.glassScale.x) ? glassHalfResBackdrop(sourceTexture, in.texCoord) : back;'


def without_background_blur(original):
    if hashlib.sha256(original.encode()).hexdigest() != VENDOR_SHA256:
        raise ValueError('029 variant requires the immutable pinned Theseus shader')
    start = original.index('static float3 glassHalfResBackdrop(')
    end = original.index('\n}\n', start) + 3
    helper = original[start:end]
    if helper.count('t.sample(') != 1 or original.count(RIM_CALL) != 1:
        raise ValueError('unexpected original rim-background convolution')
    # Remove the 25-tap binomial/Gaussian background kernel, not the analytical
    # ring/drop shadow or any lighting, colour, normal or refraction equations.
    source = original[:start] + original[end:]
    source = source.replace(RIM_CALL, 'float3 halfBack = back;', 1)
    if 'glassHalfResBackdrop' in source:
        raise ValueError('background convolution still reachable')
    # The native branch bypasses lensContour/lensFall: strengthen its *darkening
    # delta*, not band reach/width, face matrix, highlights or the whole colour.
    changes = {
        'float3 lowered = min(glassFace(halfBack, params), halfBack);':
            'float3 lowered = halfBack - 1.8 * (halfBack - min(glassFace(halfBack, params), halfBack));',
        'params.glassShadow.x * clamp(ring, 0.0, 1.0)':
            '(1.8 * params.glassShadow.x) * clamp(ring, 0.0, 1.0)',
        'glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y)':
            'glassDropShadow(dropD, params.glassShadow.z, 1.8 * params.glassShadow.y)',
    }
    for old, new in changes.items():
        expected = 2 if old.startswith('glassDropShadow') else 1
        if source.count(old) != expected:
            raise ValueError('unexpected dark-band/shadow equation: ' + old)
        source = source.replace(old, new)
    return source
