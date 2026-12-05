from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]

class ApplicationSurfacePriority(unittest.TestCase):
    def setUp(self):
        self.source = (ROOT / "src/NGWallpaperBackdrop.m").read_text()
        self.update = self.source.split("- (BOOL)updateForDock:", 1)[1]

    def test_known_springboard_remote_app_hosts_are_recognized(self):
        for name in ("SBApplicationSceneView", "SBApplicationView", "SBMainDisplaySceneView", "FBSceneLayerView"):
            self.assertIn(name, self.source)

    def test_app_scene_candidates_are_ordered_before_wallpaper_fallback(self):
        app = self.update.index("[orderedCandidates addObjectsFromArray:applicationCandidates]")
        wallpaper = self.update.index("[orderedCandidates addObjectsFromArray:wallpaperCandidates]")
        capture = self.update.index("for (UIView *source in candidates)")
        self.assertLess(app, wallpaper)
        self.assertLess(wallpaper, capture)

    def test_wallpaper_remains_fallback_and_dock_is_never_a_source(self):
        self.assertIn("[name containsString:@\"Wallpaper\"]", self.source)
        self.assertIn("view == dock", self.source)
        self.assertIn("[dock isDescendantOfView:view]", self.source)

    def test_replaced_cached_wallpaper_does_not_preempt_app_scene(self):
        self.assertIn("foreground app's remote scene must outrank", self.source)
        self.assertIn("NGIsApplicationSurface(cached)", self.update)

if __name__ == "__main__":
    unittest.main()
