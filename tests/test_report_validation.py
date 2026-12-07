import importlib.util
import json
import re
from pathlib import Path
import tempfile
import unittest

spec=importlib.util.spec_from_file_location('native_report_validator',Path(__file__).with_name('validate-report.py'))
validator=importlib.util.module_from_spec(spec); spec.loader.exec_module(validator)

class ReportValidation(unittest.TestCase):
    def verify(self, report):
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/'report.json'; path.write_text(json.dumps(report)); return validator.validate(path)
    def test_empty_pass_report_is_rejected(self):
        result=self.verify({'schema':1,'status':'passed','failures':0,'checks':[],
                            'environment':{'kind':'iOS Simulator UIKit application','hardwareProof':False}})
        self.assertEqual(result['status'],'failed')
        self.assertTrue(any('missing required assertion' in v for v in result['errors']))
    def test_failed_assertion_overrides_summary(self):
        result=self.verify({'schema':1,'status':'passed','failures':0,'checks':[{'id':'native.failure','passed':False}]})
        self.assertIn('failed assertion: native.failure',result['errors'])
    def test_duplicate_and_missing_screenshot_rejected(self):
        check={'id':'screenshot.a','passed':True,'evidence':{'file':'absent.png'}}
        result=self.verify({'schema':1,'status':'passed','failures':0,'checks':[check,check]})
        self.assertIn('duplicate assertion ids',result['errors'])
        self.assertIn('missing/invalid PNG: absent.png',result['errors'])
    def test_unchanged_gpu_output_rejected(self):
        check={'id':'dock.x.backdrop_change_changes_real_gpu_pixels','passed':True,
               'evidence':{'before':{'checksum':'123'},'after':{'checksum':'123'},'files':[]}}
        result=self.verify({'schema':1,'status':'passed','failures':0,'checks':[check]})
        self.assertTrue(any('unchanged/missing GPU checksum' in v for v in result['errors']))

    def test_theme_lifecycle_required_ids_match_harness(self):
        source=(Path(__file__).parent/'Harness/NGDockTests.mm').read_text()
        emitted=set(re.findall(r'name:\[prefix stringByAppendingString:@"\.([^\"]+)"\]',source))
        # Pixel checks use another prefix in the GPU branch, but share the same Dock IDs.
        emitted.add('backdrop_change_changes_real_gpu_pixels')
        self.assertEqual(set(validator.DOCK),emitted)
        self.assertNotIn('trait_change_switches_dark_filter',validator.DOCK)
        checks=[{'id':name,'passed':True} for name in validator.BACKBOARD]
        result=self.verify({'schema':1,'status':'passed','failures':0,'checks':checks})
        for cls in ('SBDockView','SBFloatingDockPlatterView'):
            for suffix in validator.DOCK:
                name='dock.'+cls+'.theseusClear.'+suffix
                self.assertIn('missing required assertion: '+name,result['errors'])

    def test_optics029_required_ids_replace_unadjusted_025_parity(self):
        expected_id='backboard.gpu.optics029_expected_byte_exact_12_scenes'
        health_id='backboard.gpu.optics029_face_alpha_rim_health'
        self.assertIn(expected_id,validator.BACKBOARD)
        self.assertIn(health_id,validator.BACKBOARD)
        self.assertNotIn('backboard.gpu.parity_with_original_theseus_clear',validator.BACKBOARD)
        checks=[{'id':name,'passed':True} for name in (
            'backboard.gpu.released025_byte_exact_12_scenes',
            'backboard.gpu.parity_with_original_theseus_clear')]
        result=self.verify({'schema':1,'status':'passed','failures':0,'checks':checks})
        for name in (expected_id,health_id):
            self.assertIn('missing required assertion: '+name,result['errors'])

    def test_optics029_exact_evidence_cannot_hide_missing_scenes_or_changed_bytes(self):
        check_id='backboard.gpu.optics029_expected_byte_exact_12_scenes'
        valid={'scenes':12,'comparedScenes':12,'comparedBytes':115200000,'differentBytes':0,
               'expectedRenderer':'NGReference029(frozen028)','lightingGain':1.6,
               'edgeGlowGain':0.6,'shadowGainFrom029':0.8,'refractionGain':0.75,
               'darkShadowGain':1.44,'darkRimGain':1.8,'backgroundBlur':False}
        invalid=[{},[],None]
        for change in ({'scenes':11},{'comparedScenes':11},{'comparedBytes':0},{'differentBytes':1},
                       {'differentBytes':False},{'comparedBytes':True},
                       {'expectedRenderer':'NGBaseline025'},{'lightingGain':1.0},
                       {'edgeGlowGain':1.0},{'shadowGainFrom029':1.0},
                       {'refractionGain':1.0},{'darkShadowGain':1.8},{'darkRimGain':1.0},{'backgroundBlur':True}):
            invalid.append(dict(valid,**change))
        for evidence in invalid:
            with self.subTest(evidence=evidence):
                result=self.verify({'schema':1,'status':'passed','failures':0,
                                    'checks':[{'id':check_id,'passed':True,'evidence':evidence}]})
                self.assertIn('invalid 029 independent GPU evidence: '+check_id,result['errors'])
        result=self.verify({'schema':1,'status':'passed','failures':0,
                            'checks':[{'id':check_id,'passed':True,'evidence':valid}]})
        self.assertNotIn('invalid 029 independent GPU evidence: '+check_id,result['errors'])

if __name__=='__main__': unittest.main()
