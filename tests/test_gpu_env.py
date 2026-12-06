import os
import subprocess
import tempfile
import unittest

import helpers


SCRIPT = helpers.script("usr", "local", "lib", "mdeck", "gpu-env")


class GpuEnvTest(unittest.TestCase):
    def run_helper(self, files=(), override=None):
        with tempfile.TemporaryDirectory() as tmp:
            paths = {}
            for name in ("panfrost_icd.json", "broadcom_icd.json", "v3dv_icd.json"):
                path = os.path.join(tmp, name)
                paths[name] = path
                if name in files:
                    open(path, "w").close()
            script = open(SCRIPT).read()
            for name, path in paths.items():
                script = script.replace("/usr/share/vulkan/icd.d/" + name, path)
            probe = os.path.join(tmp, "probe.sh")
            with open(probe, "w") as f:
                f.write(script + '\nprintf "%s|%s\\n" "$MDECK_GPU_DRIVER" "$MDECK_VULKAN_ICD"\n')
            env = dict(os.environ)
            if override is None:
                env.pop("MDECK_VULKAN_ICD", None)
            else:
                env["MDECK_VULKAN_ICD"] = override
            return subprocess.run(["sh", probe], env=env, capture_output=True, text=True, check=True).stdout.strip()

    def test_prefers_panfrost(self):
        out = self.run_helper({"panfrost_icd.json", "broadcom_icd.json"})
        self.assertTrue(out.startswith("panfrost|"))
        self.assertIn("panfrost_icd.json", out)

    def test_detects_broadcom_and_v3dv(self):
        out = self.run_helper({"broadcom_icd.json"})
        self.assertTrue(out.startswith("broadcom|"))
        out = self.run_helper({"v3dv_icd.json"})
        self.assertTrue(out.startswith("broadcom|"))
        self.assertIn("v3dv_icd.json", out)

    def test_existing_override_wins(self):
        with tempfile.NamedTemporaryFile() as override:
            out = self.run_helper({"panfrost_icd.json"}, override=override.name)
        self.assertEqual(out, "unknown|" + override.name)

    def test_missing_icd_is_unknown(self):
        self.assertEqual(self.run_helper(), "unknown|")


if __name__ == "__main__":
    unittest.main()
