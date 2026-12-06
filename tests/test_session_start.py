import os
import stat
import subprocess
import tempfile
import unittest

import helpers

SCRIPT = helpers.script("usr", "local", "bin", "steam-session-start")


class SessionStartTest(unittest.TestCase):
    """steam-session-start --which: gamescope when a Vulkan ICD is available."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = self.tmp.name
        self.home = os.path.join(self.root, "home")
        self.conf = os.path.join(self.root, "steam-session.conf")
        self.gamescope = os.path.join(self.root, "usr", "bin", "gamescope")
        self.icd = os.path.join(self.root, "usr", "share", "vulkan", "icd.d", "panfrost_icd.json")
        self.gpu_env = os.path.join(self.root, "gpu-env")
        for path in (self.gamescope, self.icd):
            os.makedirs(os.path.dirname(path))
            open(path, "w").close()
        os.chmod(self.gamescope, os.stat(self.gamescope).st_mode | stat.S_IXUSR)
        helper = open(helpers.script("usr", "local", "lib", "mdeck", "gpu-env")).read()
        helper = helper.replace("/usr/share/vulkan/icd.d/panfrost_icd.json", self.icd)
        helper = helper.replace("/usr/share/vulkan/icd.d/broadcom_icd.json", os.path.join(self.root, "broadcom_icd.json"))
        helper = helper.replace("/usr/share/vulkan/icd.d/v3dv_icd.json", os.path.join(self.root, "v3dv_icd.json"))
        with open(self.gpu_env, "w") as f:
            f.write(helper)
        self.set_conf("")

    def set_conf(self, text):
        with open(self.conf, "w") as f:
            f.write(text)

    def which(self):
        script = (open(SCRIPT).read().replace("/etc/steam-session.conf", self.conf)
                  .replace("/usr/bin/gamescope", self.gamescope)
                  .replace("/usr/local/lib/mdeck/gpu-env", self.gpu_env))
        copy = os.path.join(self.root, "steam-session-start")
        with open(copy, "w") as f:
            f.write(script)
        result = subprocess.run(["sh", copy, "--which"], env=dict(os.environ, HOME=self.home), capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def test_gamescope_is_the_default(self):
        self.assertEqual(self.which(), "gamescope")
        self.set_conf("SESSION=gamescope\n")
        self.assertEqual(self.which(), "gamescope")

    def test_the_conf_can_pick_xorg(self):
        self.set_conf("SESSION=xorg\n")
        self.assertEqual(self.which(), "xorg")

    def test_desktop_mode_needs_xorg(self):
        os.makedirs(os.path.join(self.home, ".config", "mdeck"))
        with open(os.path.join(self.home, ".config", "mdeck", "session"), "w") as f:
            f.write("desktop\n")
        self.assertEqual(self.which(), "xorg")

    def test_without_panvk_or_gamescope_it_is_xorg(self):
        os.remove(self.icd)
        self.assertEqual(self.which(), "xorg")
        open(self.icd, "w").close()
        os.remove(self.gamescope)
        self.assertEqual(self.which(), "xorg")

    def test_broadcom_vulkan_icd_can_start_gamescope(self):
        os.remove(self.icd)
        open(os.path.join(self.root, "broadcom_icd.json"), "w").close()
        self.assertEqual(self.which(), "gamescope")


if __name__ == "__main__":
    unittest.main()
