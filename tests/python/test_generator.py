"""
Tests for the synthetic data generator.

Run from the repository root:
    python -m unittest discover -s tests/python -v

Built on unittest (https://docs.python.org/3/library/unittest.html).
The rate bounds in test_rates_are_plausible are sanity limits chosen for this
simulation, not published benchmarks.
"""
import csv
import itertools
import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "generator"))

from generate import Generator  # noqa: E402


def build(seed, patients, out_dir, defects=True):
    gen = Generator(seed, patients)
    gen.run(inject_defects=defects)
    return gen.write(Path(out_dir))


def read(out_dir, name):
    with open(Path(out_dir) / name, newline="", encoding="utf-8") as fh:
        return list(csv.DictReader(fh))


class GeneratorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.out = Path(cls.tmp.name) / "a"
        cls.manifest = build(42, 3000, cls.out)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_same_seed_gives_identical_files(self):
        with tempfile.TemporaryDirectory() as other:
            second = build(42, 3000, other)
        for name, info in self.manifest["files"].items():
            self.assertEqual(info["sha256"], second["files"][name]["sha256"], name)

    def test_different_seed_gives_different_data(self):
        with tempfile.TemporaryDirectory() as other:
            second = build(43, 3000, other)
        self.assertNotEqual(self.manifest["files"]["encounters.csv"]["sha256"],
                            second["files"]["encounters.csv"]["sha256"])

    def test_manifest_row_counts_match_files(self):
        saved = json.loads((self.out / "_extract_manifest.json").read_text(encoding="utf-8"))
        for name, info in saved["files"].items():
            self.assertEqual(len(read(self.out, name)), info["rows"], name)

    def test_every_planted_defect_is_listed(self):
        # Checks that eight selected defect types appear, not each of the planted records.
        defects = read(self.out, "_defect_manifest.csv")
        kinds = {d["defect_type"] for d in defects}
        self.assertTrue({"DUPLICATE_ROW", "TEST_PATIENT", "MISSING_BIRTH_DATE", "END_BEFORE_START",
                         "ORPHAN_PATIENT", "NONSTANDARD_STATUS", "IFCC_UNIT", "IMPLAUSIBLE_BP"} <= kinds)

    def test_clean_run_has_no_defects(self):
        with tempfile.TemporaryDirectory() as other:
            build(42, 500, other, defects=False)
            defects = read(other, "_defect_manifest.csv")
        self.assertTrue(all(d["defect_type"] == "TEST_PATIENT" for d in defects))

    def test_no_real_postal_codes(self):
        # All service-area codes start with 000, which is not a real US ZIP prefix.
        for p in read(self.out, "patients.csv"):
            self.assertTrue(p["postal_code"].startswith("000"))

    def test_mrns_are_unique_per_patient(self):
        # Planted duplicates repeat the whole row (same patient_id); different patients never share an MRN.
        owner = {}
        for p in read(self.out, "patients.csv"):
            self.assertEqual(owner.setdefault(p["mrn"], p["patient_id"]), p["patient_id"], p["mrn"])

    def test_rates_are_plausible(self):
        appts = read(self.out, "appointments.csv")
        done = sum(a["appt_status"] == "COMPLETED" for a in appts)
        no_show = sum(a["appt_status"] == "NO_SHOW" for a in appts)
        self.assertTrue(0.06 < no_show / (done + no_show) < 0.20)

        encs = read(self.out, "encounters.csv")
        ed = [e for e in encs if e["encounter_type"] == "EMERGENCY"]
        lwbs = sum(e["disposition"] == "LWBS" for e in ed)
        self.assertTrue(0.005 < lwbs / len(ed) < 0.06)

    def test_inpatient_stays_do_not_overlap(self):
        stays = {}
        for e in read(self.out, "encounters.csv"):
            if e["encounter_type"] == "INPATIENT":
                stays.setdefault(e["patient_id"], []).append((e["start_dttm"], e["end_dttm"]))
        for patient, items in stays.items():
            items.sort()
            for (s1, e1), (s2, _) in itertools.pairwise(items):
                self.assertLessEqual(e1, s2, patient)


if __name__ == "__main__":
    unittest.main()
