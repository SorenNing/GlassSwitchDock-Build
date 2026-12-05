#!/usr/bin/env python3
"""Portable Dock-only source contracts."""
import hashlib,json,plistlib,re,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
PINNED={'Theseus':'71ca1c127a4e7fe3387361f160c4890dbd427f66'}
KEYS={'enabledDock'}
def text(p): return (ROOT/p).read_text()
def specs():
 d=plistlib.loads((ROOT/'prefs/Resources/Root.plist').read_bytes());return d.get('items',d.get('PreferenceSpecifiers',[]))
def manifest():
 d=json.loads(text('Vendor/manifest.json'));d=d.get('files',d)
 if isinstance(d,list):d={x['path']:x['sha256'] for x in d}
 return {('Vendor/'+p if not p.startswith('Vendor/') else p):(v['sha256'] if isinstance(v,dict) else v) for p,v in d.items()}
class Structure(unittest.TestCase):
 def test_vendor_subset_hashes_and_pins(self):
  hashes=manifest()
  for p,d in hashes.items():self.assertEqual(hashlib.sha256((ROOT/p).read_bytes()).hexdigest(),d,p)
  for name,pin in PINNED.items(): self.assertEqual(json.loads(text(f'Vendor/{name}/UPSTREAM.json'))['revision'],pin)
  for p in ('Vendor/Theseus/Sources/Theseus/Components/TheseusSwitch.swift',): self.assertFalse((ROOT/p).exists(),p)
 def test_dock_only_settings(self):
  values=[x for x in specs() if x.get('key')];self.assertEqual({x['key'] for x in values},KEYS);self.assertEqual(len(values),1)
  for x in values:self.assertEqual(x['defaults'],'com.ning.glassswitchdock')
  self.assertEqual(len([x for x in values if x['key']=='enabledDock' and x['cell']=='PSSwitchCell']),1)
 def test_no_product_switch_feature_source(self):
  for p in ('src','prefs'):
   for f in (ROOT/p).rglob('*'):
    if f.is_file() and f.suffix in ('.m','.mm','.h','.swift','.plist'):
     s=f.read_text(errors='ignore');self.assertNotIn('enabledSwitch',s,str(f));self.assertNotIn('NGTheseusSwitch',s,str(f));self.assertNotIn('NGRefreshSwitch',s,str(f))
  bridge=text('src/TheseusBridge.swift');self.assertIn('NGClearDockView',bridge);self.assertNotIn('TheseusSwitch(',bridge)
 def test_dock_runtime_and_material(self):
  tweak=text('src/Tweak.m');self.assertIn('SBDockView',tweak);self.assertNotIn('UISwitch.class',tweak);self.assertNotIn('NGSwitch',tweak)
  dock=text('src/NGDock.mm');self.assertIn('NGClearDockView',dock)
  b=text('src/Bridge.h')
  for f in ('NGRefreshDock','NGRemoveDock','NGRefreshDocks','NGPreferencesReload','NGStorePreference','NGBundleResources'):self.assertIn(f+'(',b)
 def test_dock_harness_kept_switch_harness_removed(self):
  for f in ('main.m','NGDockTests.m','NGResourceTests.m'):self.assertTrue((ROOT/'tests/Harness'/f).is_file())
  for f in ('NGSwitchTests.m',):self.assertFalse((ROOT/'tests/Harness'/f).exists())
  self.assertNotIn('NGRunSwitchTests',text('tests/Harness/main.m'))
if __name__=='__main__':unittest.main()
