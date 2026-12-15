import unittest
import base64
from verify_app import slug, verify_package, verify_update


class PolicyTests(unittest.TestCase):
    def test_slugs(self):
        for name, repo in [("AltTabZen", "alt-tab-zen"), ("BarZen", "bar-zen"),
                           ("CmdVZen", "cmd-v-zen"), ("SnapZen", "snap-zen")]:
            self.assertEqual(slug(name), repo)

    def test_invalid_products(self):
        for name in ("Zen", "Snap", "snapZen", "CmdV Zen", "../SnapZen", "FooZen.git"):
            with self.assertRaises(ValueError):
                slug(name)

    def test_package_owner_and_pin_must_match(self):
        url = "https://github.com/thezensuite/zen-kit.git"
        manifest = f'.package(url: "{url}", exact: "0.2.0")'
        pin = {"identity": "zen-kit", "location": url, "state": {"version": "0.2.0"}}
        self.assertEqual(verify_package(manifest, {"pins": [pin]}), "0.2.0")
        fork = "https://github.com/other/zen-kit.git"
        with self.assertRaises(ValueError):
            verify_package(manifest.replace(url, fork), {"pins": [pin]})
        for override in ({"location": fork}, {"state": {"version": "0.1.0"}}):
            with self.assertRaises(ValueError):
                verify_package(manifest, {"pins": [{**pin, **override}]})

    def test_unconfigured_updater_must_stay_off(self):
        verify_update({}, {"capabilities": []})
        with self.assertRaises(ValueError):
            verify_update({"SUEnableAutomaticChecks": True}, {"capabilities": []})
        with self.assertRaises(ValueError):
            verify_update({}, {"capabilities": ["updates"]})

    def test_release_metadata_is_bound_to_the_app(self):
        app = {"capabilities": ["updates"], "repository": "owner/snap-zen"}
        meta = dict(SUPublicEDKey=base64.b64encode(bytes(range(32))).decode(),
                    SUFeedURL="https://github.com/owner/snap-zen/releases/latest/download/appcast.xml",
                    SURequireSignedFeed=True, SURequireFeedBundleIdentifier=True,
                    SUVerifyUpdateBeforeExtraction=True)
        verify_update(meta, app)
        for field in meta:
            broken = meta.copy()
            del broken[field]
            with self.assertRaises(ValueError):
                verify_update(broken, app)


if __name__ == "__main__":
    unittest.main()
