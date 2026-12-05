import ctypes
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]
class WallpaperPolicy(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp=tempfile.TemporaryDirectory(); root=Path(cls.tmp.name)
        source=root/'policy.c'
        source.write_text('#include "NGWallpaperPolicy.h"\n'
            'bool expired(bool h,bool w,double last,double now){return NGWallpaperFrameExpired(h,w,last,now);}\n'
            'bool publish(uint64_t a,uint64_t b,bool c,bool d){return NGWallpaperCanPublish(a,b,c,d);}\n'
            'bool ready(uint64_t a,uint64_t b,uint64_t c,uint64_t d,bool e){return NGDockFrameCurrent(a,b,c,d,e);}\n')
        cc=shutil.which('cc')
        if not cc: raise RuntimeError('C compiler required for actual production policy tests')
        subprocess.run([cc,'-shared','-fPIC','-I',str(ROOT/'src'),str(source),'-o',str(root/'policy.so')],check=True,capture_output=True)
        cls.lib=ctypes.CDLL(str(root/'policy.so'))
        cls.lib.expired.argtypes=[ctypes.c_bool,ctypes.c_bool,ctypes.c_double,ctypes.c_double]
        cls.lib.publish.argtypes=[ctypes.c_uint64,ctypes.c_uint64,ctypes.c_bool,ctypes.c_bool]
        cls.lib.ready.argtypes=[ctypes.c_uint64]*4+[ctypes.c_bool]
        for name in ('expired','publish','ready'): getattr(cls.lib,name).restype=ctypes.c_bool
    @classmethod
    def tearDownClass(cls): cls.tmp.cleanup()
    def test_failed_capture_cannot_retain_wallpaper_forever(self):
        self.assertFalse(self.lib.expired(True,True,10,11.9))
        self.assertTrue(self.lib.expired(True,True,10,12.01))
        self.assertTrue(self.lib.expired(True,False,10,10.01))
        self.assertFalse(self.lib.expired(False,False,0,100))
    def test_inflight_capture_after_invalidation_is_rejected(self):
        self.assertTrue(self.lib.publish(10,10,True,True))
        self.assertFalse(self.lib.publish(10,11,True,True))
        self.assertFalse(self.lib.publish(10,10,False,True))
        self.assertFalse(self.lib.publish(10,10,True,False))
    def test_gpu_late_completion_source_and_binding_rejection(self):
        self.assertTrue(self.lib.ready(10,10,3,3,True))
        for args in ((10,11,3,3,True),(10,10,3,4,True),(10,10,3,3,False)):
            self.assertFalse(self.lib.ready(*args))
    def test_real_source_calls_tested_policy_and_preserves_optics(self):
        capture=(ROOT/'src/NGWallpaperBackdrop.m').read_text(); dock=(ROOT/'src/NGDock.mm').read_text()
        for name in ('NGWallpaperFrameExpired','NGWallpaperCanPublish'): self.assertIn(name+'(',capture)
        self.assertIn('NGDockFrameCurrent(',dock)
        self.assertIn('view == dock',capture)
        self.assertIn('containsDock',capture)
        self.assertIn('if (rediscover)',capture)
        self.assertIn('opaque>=120)',capture)
        self.assertNotIn('opaque>=120 && lit',capture)
        self.assertIn('NSDefaultRunLoopMode',dock)
        self.assertIn('UITrackingRunLoopMode',capture)
        self.assertIn('GLSGlassStyleClear',dock)
        self.assertIn('TheseusConfiguration.clear',(ROOT/'src/TheseusBridge.swift').read_text())
        self.assertIn('didSet { onPresent = onReady }',(ROOT/'src/TheseusBridge.swift').read_text())
