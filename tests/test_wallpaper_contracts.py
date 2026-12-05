"""Focused contracts for wallpaper refresh safety and native test coverage."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]

class WallpaperContracts(unittest.TestCase):
    def setUp(self):
        self.source = (ROOT/'src/NGWallpaperBackdrop.m').read_text()

    def test_empty_geometry_is_rejected_before_padding(self):
        method = self.source.split('- (BOOL)updateForDock:',1)[1]
        self.assertLess(method.index('CGRectIsEmpty(background.bounds)'), method.index('CGRectInset(onScreen'))
        self.assertIn('recordCaptureFailure:@"Dock capture window unavailable"',method)
        self.assertIn('recordCaptureFailure:@"Wallpaper capture geometry unavailable"',method)

    def test_discovery_prioritizes_foreground_app_then_wallpaper_fallback(self):
        app = self.source.index('[orderedCandidates addObjectsFromArray:applicationCandidates]')
        wallpaper = self.source.index('[orderedCandidates addObjectsFromArray:wallpaperCandidates]')
        loop = self.source.index('for (UIView *source in candidates)')
        self.assertLess(app, wallpaper)
        self.assertLess(wallpaper, loop)
        self.assertIn('NGCollectSourceViews(candidate,dock,discoveredApplication,discoveredWallpaper)', self.source)
        self.assertIn('view.subviews.reverseObjectEnumerator', self.source)
        self.assertIn('[name containsString:@"Wallpaper"]', self.source)
        self.assertNotIn('discovered.reverseObjectEnumerator', self.source)

    def test_identical_thumbnail_has_bounded_full_frame_revalidation(self):
        self.assertRegex(self.source,r'isEqualToString:_lastProbeDigest\].*now-_lastFullValidation<3\.0')
        self.assertIn('_lastFullValidation=_lastSuccess',self.source)
        self.assertIn('_lastCapture-_lastSuccess>=0.3',self.source)
        full_valid = self.source.index('_wallpaperSource=source;')
        self.assertGreater(self.source.index('_lastProbeDigest=probeDrew ? probe : nil'),full_valid)

    def test_sampler_suite_is_connected_and_replacement_checked_repeatedly(self):
        main = (ROOT/'tests/Harness/main.m').read_text()
        self.assertIn('NGRunWallpaperEdgeTests(r,root,finish)',main)
        edge = (ROOT/'tests/Harness/NGWallpaperEdgeTests.m').read_text()
        validator = (ROOT/'tests/validate-report.py').read_text()
        for name in ('equal_thumbnail_updates_full_frame','replacement_remains_selected_across_rescans',
                     'empty_capture_geometry_expires_stale_frame','missing_window_expires_stale_frame',
                     'failed_full_capture_retries_unchanged_probe'):
            self.assertIn(name,edge)
            self.assertIn(name,validator)

if __name__ == '__main__':
    unittest.main()
