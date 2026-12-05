"""Portable repair regressions; native renderer/hierarchy assertions are not run here."""
import ctypes
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class ResourcePaths(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        root = Path(cls.tmp.name)
        source = root / 'paths.c'
        source.write_text('#include "NGResourcePaths.h"\n'
                          'bool prefix(const char *p,size_t *n){return NGResourcePrefixLength(p,n);}\n')
        cc = shutil.which('cc')
        if not cc:
            raise RuntimeError('C compiler required for real production prefix helper tests')
        subprocess.run([cc, '-shared', '-fPIC', '-Wall', '-Wextra', '-Werror',
                        '-I', str(ROOT/'src'), str(source), '-o', str(root/'paths.so')],
                       check=True, capture_output=True)
        cls.lib = ctypes.CDLL(str(root/'paths.so'))
        cls.lib.prefix.argtypes = [ctypes.c_char_p, ctypes.POINTER(ctypes.c_size_t)]
        cls.lib.prefix.restype = ctypes.c_bool

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_real_c_prefix_rootful_rootless_roothide_utf8(self):
        suffixes = ('/Library/MobileSubstrate/DynamicLibraries/GlassSwitchDock.dylib',
                    '/usr/lib/TweakInject/GlassSwitchDock.dylib',
                    '/Library/PreferenceBundles/GlassSwitchDockPrefs.bundle/GlassSwitchDockPrefs')
        for prefix in ('', '/var/jb', '/private/var/containers/Bundle/.jbroot-1234', '/var/测试😀'):
            for suffix in suffixes:
                with self.subTest(prefix=prefix, suffix=suffix):
                    raw = (prefix+suffix).encode('utf-8')
                    length = ctypes.c_size_t(999)
                    self.assertTrue(self.lib.prefix(raw, ctypes.byref(length)))
                    self.assertEqual(length.value, len(prefix.encode('utf-8')))
                    self.assertEqual(raw[:length.value].decode('utf-8') or '/', prefix or '/')

    def test_reject_unknown_relative_null_and_trailing_paths(self):
        for raw in (None, b'', b'Library/MobileSubstrate/DynamicLibraries/GlassSwitchDock.dylib',
                    b'/tmp/Other.dylib', b'/usr/lib/TweakInject/GlassSwitchDock.dylib.bad'):
            length = ctypes.c_size_t(999)
            self.assertFalse(self.lib.prefix(raw, ctypes.byref(length)))
            self.assertEqual(length.value, 999)
        self.assertFalse(self.lib.prefix(b'/usr/lib/TweakInject/GlassSwitchDock.dylib', None))

class RepairWiring(unittest.TestCase):
    def text(self, path):
        return (ROOT/path).read_text()

    def test_objc_prefix_uses_bytes_and_absolute_root(self):
        source = self.text('src/NGResources.m')
        self.assertIn('NGResourcePrefixLength(raw,&prefixLength)', source)
        self.assertIn('initWithBytes:raw length:prefixLength encoding:NSUTF8StringEncoding', source)
        self.assertIn(': @"/";', source)
        self.assertNotIn('substringToIndex:prefixLength', source)

    def test_renderer_reactivation_precedes_unchanged_frame_gate(self):
        source = self.text('src/NGDock.mm')
        start = source.index('BOOL geometryChanged=binding.dirty;')
        gate = source.index('if (!NGDockNeedsRender(', start)
        self.assertIn('setRenderingActive:YES', source[start:gate])
        bridge = self.text('src/TheseusBridge.swift')
        self.assertIn('value ? isRendering : !isRendering', bridge)
        self.assertNotIn('MetalContext.shared', bridge)
        self.assertIn('ready_stopped_renderer_recovers_unchanged', self.text('tests/Harness/NGDockTests.m'))

    def test_coverage_before_candidate_slot_and_independent_floating_fixture(self):
        source = self.text('src/NGWallpaperBackdrop.m')
        collect = source[:source.index('static NSDictionary *NGInspectWallpaperImage')]
        self.assertLess(collect.index('CGRectIntersection(rect,view.bounds)'), collect.index('[result addObject:view]'))
        self.assertIn('>=rect.size.width*rect.size.height*0.98', collect)
        self.assertIn('@interface SBFloatingDockPlatterView : UIView', self.text('tests/Harness/NGHarness.h'))
        self.assertIn('i<8', self.text('tests/Harness/NGWallpaperTests.m'))
        self.assertIn('eight_invalid_candidates_do_not_starve_valid_source', self.text('tests/validate-report.py'))

    def test_bounded_deduplicated_diagnostics_are_wired(self):
        source = self.text('src/Tweak.m')
        self.assertIn('seen[128]', source)
        self.assertIn('if (count>=128) return;', source)
        self.assertIn('(flags&0xffffffffu)', source)
        capture = self.text('src/NGWallpaperBackdrop.m')
        for stage in ('NGDockStageDiscovery', 'NGDockStageCaptureFailed'):
            self.assertIn('NGDockLogStage('+stage, capture)
        self.assertIn('NGDockLogStage(.bridgeState, nil, 0, flags)', self.text('src/TheseusBridge.swift'))
