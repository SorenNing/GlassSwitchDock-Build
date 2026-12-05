#!/usr/bin/env python3
"""Portable source contracts. These checks do not claim native UIKit execution."""
import hashlib
import json
from pathlib import Path
import plistlib
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
PINNED = {'Theseus':'71ca1c127a4e7fe3387361f160c4890dbd427f66',
          'Glassify':'a8e52aa9c015502fb68d5f81687698f11df6977d'}
KEYS = {'enabledDock','dockStyle'}

def text(path): return (ROOT/path).read_text()
def specs():
    data=plistlib.loads((ROOT/'prefs/Resources/Root.plist').read_bytes())
    return data if isinstance(data,list) else data.get('items',data.get('PreferenceSpecifiers',[]))
def manifest():
    data=json.loads(text('Vendor/manifest.json')); data=data.get('files',data)
    if isinstance(data,list): data={v['path']:v['sha256'] for v in data}
    return {('Vendor/'+p if not p.startswith('Vendor/') else p):(v['sha256'] if isinstance(v,dict) else v) for p,v in data.items()}

class Structure(unittest.TestCase):
    def test_vendor_revisions_and_complete_byte_identity(self):
        hashes=manifest(); files={p.relative_to(ROOT).as_posix() for name in PINNED for p in (ROOT/'Vendor'/name).rglob('*') if p.is_file() and p.name!='.DS_Store'}
        metadata={'Vendor/'+name+'/UPSTREAM.json' for name in PINNED}
        self.assertEqual(set(hashes)-metadata,files-metadata,'manifest must cover complete original distributions')
        for name,pin in PINNED.items():
            self.assertEqual(json.loads(text('Vendor/'+name+'/UPSTREAM.json'))['revision'],pin)
        for path,digest in hashes.items():
            with self.subTest(path=path): self.assertEqual(hashlib.sha256((ROOT/path).read_bytes()).hexdigest(),digest)
        self.assertEqual(len(list((ROOT/'Vendor/Theseus/Sources').rglob('*.swift'))),33)
        self.assertEqual(len(list((ROOT/'Vendor/Theseus/Sources').rglob('*.metal'))),1)
        self.assertEqual(len(list((ROOT/'Vendor/Glassify/Sources/Glassify/Core').glob('*.cpp'))),4)
        self.assertEqual(len(list((ROOT/'Vendor/Glassify/Sources/Glassify/Platform').glob('*.mm'))),16)
    def test_exactly_two_dock_settings_one_domain(self):
        values=[s for s in specs() if s.get('key')]
        self.assertEqual(len(values),2); self.assertEqual({s['key'] for s in values},KEYS)
        self.assertEqual({s['defaults'] for s in values},{'com.ning.glassswitchdock'})
        for spec in values:
            with self.subTest(key=spec['key']):
                if spec['key'].endswith('Style'):
                    self.assertEqual(spec.get('validValues',spec.get('values')),[0,1])
                    self.assertEqual(spec['default'],0)
                    self.assertEqual(len(spec.get('validTitles',spec.get('titles',[]))),2)
                else: self.assertEqual(spec['cell'],'PSSwitchCell'); self.assertIs(spec['default'],True)
        self.assertEqual(len(list((ROOT/'prefs/Resources').glob('entry.plist'))),1)
        info=plistlib.loads((ROOT/'prefs/Resources/Info.plist').read_bytes())
        self.assertEqual(info['CFBundleExecutable'],'GlassSwitchDockPrefs')
    def test_no_liquid_switch_runtime_or_compiled_vendor_control(self):
        bridge=text('src/TheseusBridge.swift')
        self.assertIn('TheseusConfiguration.clear',bridge)
        for p in (ROOT/'src').glob('*'):
            if p.suffix in {'.m','.mm','.swift','.h'}:
                for token in ('enabledSwitch','NGRefreshSwitch','NGTheseusSwitch','TheseusSwitch()','NGSwitchComponent'):
                    self.assertNotIn(token,p.read_text(),str(p))
        self.assertFalse((ROOT/'src/NGSwitch.m').exists())
        self.assertFalse((ROOT/'tests/Harness/NGSwitchTests.m').exists())
        self.assertIn("('TheseusSwitch.swift', 'TheseusSlider.swift')",text('tools/project.py'))
        self.assertNotRegex(bridge,r'glassStyle\s*=\s*\.iOS26|iosVersionOverride\s*=|tierOverride\s*=')
        self.assertIn('config.captureMethod = .layerRendering',bridge)
        self.assertNotIn('metalLayer == nil { onReady?()',bridge)
    def test_springboard_only_hook_gate_and_local_materialization(self):
        filt=plistlib.loads((ROOT/'src/Filter.plist').read_bytes())
        self.assertEqual(filt,{'Filter':{'Bundles':['com.apple.springboard']}})
        tweak=text('src/Tweak.m')
        self.assertIn('if (!NGIsSpringBoard()) return;',tweak)
        self.assertIn('!original || *original',tweak)
        self.assertIn('class_addMethod(cls,sel',tweak)
        self.assertIn('NGInstallPrefix()',tweak)
        self.assertIn('NGFindExistingDocks',tweak)
        self.assertIn('attempt<4',tweak)
        self.assertNotIn('UISwitch.class',tweak)
        self.assertNotIn('gNGDockAppPaused',text('src/NGDockLifecycle.h')+text('src/NGDock.mm'))
        self.assertLess(tweak.index('static void NGDockLayout'),tweak.index('void NGInstallDockHooks'))
        self.assertLess(text('src/NGDockLifecycle.h').index('static void NGDockResetAll(void);'),text('src/NGDockLifecycle.h').index('NGDockResetAll();'))
    def test_material_defaults_and_no_demo_controls(self):
        dock=text('src/NGDock.mm')
        self.assertIn('GLSGlassStyleClear',dock); self.assertIn('UIColor.secondarySystemFillColor',dock)
        self.assertNotRegex(dock,r'GLSGlassButton\s*\*|UILabel|UISlider|GLSSlider|TheseusSlider|setTitle:|\.font\s*=')
        self.assertRegex(dock,r'userInteractionEnabled\s*=\s*NO')
        self.assertRegex(dock,r'isAccessibilityElement\s*=\s*NO')
        self.assertNotRegex(dock,r'blurLodBias\s*=|frost\s*=|adaptsColorScheme\s*=')
    def test_runtime_resource_and_test_isolation_contract(self):
        bridge=text('src/Bridge.h')
        for function in ('NGRefreshDock','NGRemoveDock','NGRefreshDocks','NGPreferencesReload','NGStorePreference','NGBundleResources','NGBundleGlassify'):
            self.assertIn(function+'(',bridge)
        resources=text('src/NGResources.m')
        self.assertIn('GlassSwitchDockResources.bundle',resources); self.assertIn('GlassifyShaders.bundle',resources)
        self.assertRegex(resources,r'(?s)#if(?:n?def|\s+).*?NG_TESTING.*?NG_TEST_PREFS')
        self.assertIn('NGBundleGlassify',text('src/resource_bundle_accessor.h'))
        tweak=text('src/Tweak.m')
        self.assertRegex(tweak,r'(?s)#ifndef NG_TESTING\s*__attribute__\s*\(\(constructor\)\)')
    def test_real_gpu_and_hook_harness_remains_strict(self):
        self.assertIn('glass.captureSnapshot',text('tests/Harness/NGTheseusProbe.swift'))
        self.assertIn('actual_shader_execution_readback',text('tests/Harness/NGResourceTests.m'))
        self.assertIn('backdrop_change_changes_real_gpu_pixels',text('tests/Harness/NGDockTests.m'))
        self.assertIn('NGTestInstallDockHooks();',text('tests/Harness/NGHookTests.m'))
        self.assertIn('hooks.window_layout_reaches_binding',text('tests/validate-report.py'))
        self.assertIn('validate-report.py',text('tools/ci-result.py'))
        self.assertIn('progress.json',text('tests/run-simulator.py')+text('tests/Harness/NGHarness.m'))
    def test_wallpaper_reentrant_capture_retains_renderer_and_epoch(self):
        source=text('src/NGWallpaperBackdrop.m')
        self.assertIn('UIGraphicsImageRenderer *renderer=_bitmapRenderer;',source)
        self.assertIn('!NSThread.isMainThread || _capturing',source)
        self.assertIn('@finally { _capturing=NO; }',source)
        self.assertIn('hierarchyAttempts++<2',source)
        self.assertIn('[source.layer renderInContext:',source)
        self.assertIn('drawViewHierarchyInRect:source.bounds afterScreenUpdates:NO',source)
        self.assertIn('initWithLayer:',source)

if __name__=='__main__': unittest.main()
