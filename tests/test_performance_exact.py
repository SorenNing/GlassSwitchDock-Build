#!/usr/bin/env python3
"""Production CPU regressions; portable C++ execution is not a GPU/device claim."""
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

def function(source, name):
    match = re.search(r'^(?:static )?(?:void|RenderUniformSet) ' + name + r'\(', source, re.M)
    if not match:
        raise AssertionError('missing definition: ' + name)
    begin = source.index('{', match.start())
    depth = 1
    end = begin + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[match.start():end]

def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()

def gpu_commands(source):
    tail = source[source.index('    // Pass 1 & 2:'):source.index('\nvoid NGTheseusRendererShutdown')]
    tail = tail.replace('    NGTheseusGlassParams params;\n    NGTheseusBuildClearParams(vpW, vpH, radiusPt, pixelsPerPoint, isDark, continuousCapsule, true, &params);', '    UNIFORMS_FROM_EXACT_KEY')
    tail = tail.replace('    const NGTheseusGlassParams &params = uniforms.glass;', '    UNIFORMS_FROM_EXACT_KEY')
    return tail

def compile_run(code):
    compiler = shutil.which('clang++') or shutil.which('c++')
    if not compiler:
        raise RuntimeError('C++ compiler required for real CPU regression execution')
    with tempfile.TemporaryDirectory(prefix='ng-exact-') as tmp:
        src = pathlib.Path(tmp) / 'main.cpp'
        binary = pathlib.Path(tmp) / 'regressions'
        src.write_text(code)
        compile_result = subprocess.run([compiler, '-std=c++17', '-O2', '-pthread', '-Wall', '-Wextra', '-Werror',
                        '-I', str(ROOT / 'backboard'), str(src), '-o', str(binary)],
                       capture_output=True, text=True, timeout=180)
        if compile_result.returncode:
            raise AssertionError(compile_result.stdout + compile_result.stderr)
        result = subprocess.run([str(binary)], check=True, capture_output=True, text=True, timeout=180)
        print(result.stdout.strip())
        return result.stdout

class ExactPerformance(unittest.TestCase):
    def test_frozen_025_optical_equations_and_gpu_commands(self):
        baseline = json.loads((ROOT / 'tests/baseline-025-optics.json').read_text())
        source = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        for name, expected in baseline['functions'].items():
            self.assertEqual(digest(function(source, name)), expected, name)
        self.assertEqual(digest(gpu_commands(source)), baseline['gpu_commands'])
        for path, expected in baseline['unchanged_files'].items():
            self.assertEqual(hashlib.sha256((ROOT / path).read_bytes()).hexdigest(), expected, path)
        start = source.index('    float pixelsPerPoint = 3.0f;')
        end = source.index('\n\n', source.index('    float blurPixelsPerPoint =', start))
        self.assertEqual(digest(source[start:end]), baseline['geometry_and_resolution'])
        self.assertNotIn('sleep', source)
        self.assertNotIn('waitUntilCompleted', source)

    def test_real_uniform_cache_matches_original_bytes(self):
        source = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        hdr = (ROOT / 'backboard/NGTheseusClearRenderer.h').read_text()
        structs = hdr[hdr.index('typedef struct NGTheseusBlurParams'):hdr.index('#ifdef __cplusplus\nstatic_assert')]
        constants = '\n'.join(re.findall(r'^static constexpr float .*$', source, re.M))
        equations = '\n'.join(function(source, name) for name in
                               ['NGTheseusComputeBlurSpec', 'NGTheseusComputeGaussianWeights', 'NGTheseusBuildClearParams'])
        value = source[source.index('struct RenderUniformSet {'):source.index('static NGExactCache<')]
        code = '''#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <cstdint>
using std::isfinite;
#include "NGExactCache.h"
struct alignas(8) simd_float2 { float x, y; };
struct alignas(16) simd_float4 { float x, y, z, w; };
static simd_float2 simd_make_float2(float x, float y) { return {x,y}; }
static simd_float4 simd_make_float4(float x,float y,float z,float w) { return {x,y,z,w}; }
''' + structs + '\n' + constants + '\n' + equations + '\n' + value + r'''
static uint32_t state = 12345;
static uint32_t random32() { state ^= state << 13; state ^= state >> 17; return state ^= state << 5; }
int main() {
    static_assert(sizeof(NGTheseusGlassParams) == 1152, "production layout");
    static_assert(offsetof(NGTheseusGlassParams, tint) == 96, "production alignment");
    NGExactCache<NGRenderUniformKey, RenderUniformSet, 4> cache;
    unsigned calls = 0, checks = 0;
    auto build = [&](const NGRenderUniformKey &k) { ++calls; return BuildRenderUniformSet(k); };
    for (unsigned i = 0; i < 25000; ++i) {
        NGRenderUniformKey key{float(60 + random32()%1600), float(20 + random32()%400),
            float(random32()%20000)/100.f, float(50 + random32()%351)/100.f,
            float(25 + random32()%176)/100.f, bool(i&1), bool(i&2)};
        for (unsigned repeat = 0; repeat < 4; ++repeat) {
            auto actual = cache.get(key, build);
            NGTheseusGlassParams expected;
            NGTheseusBuildClearParams(key.width,key.height,key.radius,key.scale,key.isDark,key.continuousCapsule,true,&expected);
            assert(!memcmp(&actual.glass,&expected,sizeof(expected)));
            int32_t dr,cr; float ds,cs;
            NGTheseusComputeBlurSpec(key.blurScale,&dr,&ds,&cr,&cs);
            assert(dr==actual.detailRadius && cr==actual.coarseRadius);
            assert(NGFloatBits(ds)==NGFloatBits(actual.detailSigma) && NGFloatBits(cs)==NGFloatBits(actual.coarseSigma));
            ++checks;
        }
    }
    assert(calls == 25000);
    unsigned before = calls;
    NGRenderUniformKey keys[4] = {{1,2,3,4,1,false,false},{2,2,3,4,1,false,false},
                                  {3,2,3,4,1,false,false},{4,2,3,4,1,false,false}};
    cache.clear();
    for (auto &k:keys) cache.get(k,build);
    for (unsigned i=0;i<1000;++i) cache.get(keys[i%4],build);
    assert(calls==before+4);
    auto next = keys[0]; next.width=std::nextafter(next.width,2.f);
    cache.get(next,build); assert(calls==before+5);
    next=keys[0]; next.width=-0.f; cache.get(next,build);
    next.width=0.f; before=calls; cache.get(next,build); assert(calls==before+1);
    cache.clear(); before=calls; cache.get(next,build); assert(calls==before+1);
    std::printf("UNIFORM_BYTES_EXACT_OK cases=%u bytes=%u cache_hits=75000 nextafter/signed_zero/reset=PASS\n", checks,checks*1152);
}
'''
        self.assertIn('UNIFORM_BYTES_EXACT_OK', compile_run(code))

    def test_atomic_route_collisions_concurrency_and_negative_passthrough(self):
        code = (ROOT / 'tests/route-table-test.cpp').read_text()
        self.assertIn('ATOMIC_ROUTES_OK', compile_run(code))

if __name__ == '__main__':
    unittest.main()
