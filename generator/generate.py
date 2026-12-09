#!/usr/bin/env python3
"""
Jem Valley Health - synthetic source-system extract generator.

Writes CSV files that imitate a nightly extract from a hospital's operational
system: patients, appointments, encounters, diagnoses, vitals and lab results.
Every person, provider, place and event is invented.

The same seed, generator version and Python produce the same files, so a clone of the
repository can rebuild the same database.

A small, documented number of data-quality defects is injected on purpose
(see _defect_manifest.csv) so the ETL's validation rules have something real
to catch. Use --no-defects to turn this off.

Usage:
    python generate.py --out ../data/raw
    python generate.py --out ../data/raw --seed 7 --patients 5000

Techniques and background:
    Poisson sampling: Knuth's method, as described at
        https://en.wikipedia.org/wiki/Poisson_distribution
    Synthetic patient generation: background reading on Synthea
        (https://synthetichealth.github.io/synthea/). No Synthea code or records are used.
    HbA1c unit conversion: NGSP master equation, https://ngsp.org/ifccngsp.asp
Probabilities, dates and the three scenario start dates are this project's own
design choices, not sourced values.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import heapq
import json
import math
import random
from datetime import date, datetime, timedelta
from pathlib import Path

import reference_data as ref

GENERATOR_VERSION = "1.0.0"

# Time window
PERIOD_START = datetime(2024, 1, 1)
PERIOD_END = datetime(2026, 1, 1)           # exclusive: activity covers 2024-2025
EXTRACT_DTTM = datetime(2026, 1, 2, 2, 0)   # when the "nightly extract" ran
SCHEDULE_END = datetime(2026, 3, 1)         # appointments already booked ahead
REF_DATE = date(2024, 1, 1)                 # patient ages are drawn relative to this

# Fictional operational changes, so the dashboards have a story to tell.
TEXT_REMINDERS_START = datetime(2025, 1, 1)       # lowers clinic no-shows
PROVIDER_IN_TRIAGE_START = datetime(2025, 4, 1)   # shortens ED door-to-provider
TRANSITION_CALLS_START = datetime(2025, 7, 1)     # lowers 30-day readmissions

# ED arrivals by hour of day (relative weights). Busy late morning to evening.
HOUR_WEIGHTS = [2.0, 1.6, 1.3, 1.1, 1.0, 1.1, 1.6, 2.4, 3.4, 4.3, 4.9, 5.1,
                5.1, 5.0, 4.9, 4.8, 4.8, 4.9, 4.8, 4.4, 3.9, 3.4, 2.9, 2.4]
PEAK_HOUR_WEIGHT = max(HOUR_WEIGHTS)

DIABETES, HYPERTENSION, HEART_FAILURE, COPD = "E11.9", "I10", "I50.9", "J44.9"
HYPERLIPIDEMIA, OA_KNEE, OA_HIP, LUNG_CANCER = "E78.5", "M17.11", "M16.11", "C34.90"
ASTHMA = "J45.909"

DTTM_FMT = "%Y-%m-%d %H:%M:%S"


def fmt_dt(value):
    if value is None:
        return ""
    if isinstance(value, datetime):
        return value.strftime(DTTM_FMT)
    return value.isoformat()


def poisson(rng: random.Random, lam: float) -> int:
    """Poisson draw by Knuth's multiplication method; fine for the small rates used here."""
    if lam <= 0:
        return 0
    limit, k, p = math.exp(-lam), 0, 1.0
    while True:
        p *= rng.random()
        if p <= limit:
            return k
        k += 1


def lognormal(rng: random.Random, median: float, sigma: float) -> float:
    return median * math.exp(rng.gauss(0, sigma))


def random_dt(rng, start: datetime, end: datetime) -> datetime:
    seconds = rng.uniform(0, (end - start).total_seconds())
    return (start + timedelta(seconds=seconds)).replace(microsecond=0)


def age_on(birth: date, when) -> int:
    d = when.date() if isinstance(when, datetime) else when
    return d.year - birth.year - ((d.month, d.day) < (birth.month, birth.day))


class Generator:
    def __init__(self, seed: int, n_patients: int):
        self.rng = random.Random(seed)  # nosec B311 - simulation, not security
        self.seed = seed
        self.n_patients = n_patients
        self.enc_seq = 0
        self.appt_seq = 0
        self.vital_seq = 0
        self.lab_seq = 0
        self.patients, self.conditions = [], []
        self.encounters, self.diagnoses = [], []
        self.appointments, self.vitals, self.labs = [], [], []
        self.defects = []
        self.used_mrns = set()
        self._build_provider_history()

    # Providers and their department history
    def _build_provider_history(self):
        self.provider_history = []   # (provider_id, dept_id, from, to)
        self.provider_info = {}
        for pid, first, last, cred, spec, hire, term in ref.PROVIDERS:
            self.provider_info[pid] = {"specialty": spec, "hire": hire, "term": term}
            rows = ref.PROVIDER_DEPT_HISTORY_OVERRIDES.get(
                pid, [(ref.HOME_DEPT_BY_SPECIALTY[spec], hire, term)])
            for dept, frm, to in rows:
                self.provider_history.append((pid, dept, frm, to))

    def provider_dept(self, pid, when: datetime):
        d = when.date()
        for p, dept, frm, to in self.provider_history:
            if p == pid and frm <= d and (to is None or d <= to):
                return dept
        return None

    def providers_in_dept(self, dept, when: datetime):
        d = when.date()
        return [p for p, dp, frm, to in self.provider_history
                if dp == dept and frm <= d and (to is None or d <= to)]

    def providers_for_unit(self, unit, when: datetime):
        d = when.date()
        specs = ref.UNIT_STAFFING[unit]
        return [pid for pid, info in self.provider_info.items()
                if info["specialty"] in specs and info["hire"] <= d
                and (info["term"] is None or d <= info["term"])]

    # Patients
    def make_patient(self, i: int) -> dict:
        rng = self.rng
        sex = "F" if rng.random() < 0.51 else "M"
        band = rng.choices([(0, 17), (18, 34), (35, 49), (50, 64), (65, 79), (80, 95)],
                           weights=[22, 22, 18, 18, 14, 6])[0]
        age = rng.uniform(band[0], band[1] + 0.999)
        birth = REF_DATE - timedelta(days=int(age * 365.25))
        age_i = int(age)

        if age_i < 18:
            payer = rng.choices(["Medicaid", "Commercial", "Self-Pay"], [40, 55, 5])[0]
        elif age_i < 65:
            payer = rng.choices(["Commercial", "Medicaid", "Self-Pay", "Medicare"],
                                [62, 22, 8, 8])[0]
        else:
            payer = rng.choices(["Medicare", "Commercial", "Medicaid"], [92, 5, 3])[0]

        first = rng.choice(ref.FIRST_NAMES_F if sex == "F" else ref.FIRST_NAMES_M)
        # MRNs are random but must be unique: draw again on the rare collision.
        mrn = f"JV{rng.randint(1000000, 9999999)}{i % 10}"
        while mrn in self.used_mrns:
            mrn = f"JV{rng.randint(1000000, 9999999)}{i % 10}"
        self.used_mrns.add(mrn)
        p = {
            "patient_id": f"P{i:07d}",
            "mrn": mrn,
            "first_name": first,
            "last_name": rng.choice(ref.LAST_NAMES),
            "sex": sex,
            "birth_date": birth,
            "race": rng.choices(ref.RACES, ref.RACE_WEIGHTS)[0],
            "ethnicity": "Hispanic or Latino" if rng.random() < 0.18 else "Not Hispanic or Latino",
            "payer_class": payer,
            "postal_code": rng.choices(ref.SERVICE_AREA_ZIPS, ref.ZIP_WEIGHTS)[0],
            "pcp_provider_id": None,
            "deceased_dttm": None,
            "_age": age_i,
            "_cond": {},
            "_stays": [],
        }

        # Primary care attribution (about 8% have no assigned PCP).
        if rng.random() > 0.08:
            if age_i < 18:
                p["pcp_provider_id"] = rng.choice(["PRV024", "PRV025", "PRV026", "PRV027"])
            elif rng.random() < 0.6:
                p["pcp_provider_id"] = rng.choice(["PRV017", "PRV018", "PRV019", "PRV020"])
            else:
                p["pcp_provider_id"] = rng.choice(["PRV021", "PRV022", "PRV023"])

        # Chronic conditions (problem list), prevalence rises with age.
        def has(prob_by_band):
            if age_i < 18:
                prob = prob_by_band[0]
            elif age_i < 40:
                prob = prob_by_band[1]
            elif age_i < 65:
                prob = prob_by_band[2]
            else:
                prob = prob_by_band[3]
            return rng.random() < prob

        def onset():
            if rng.random() < 0.85:
                return random_dt(rng, datetime(2008, 1, 1), PERIOD_START).date()
            return random_dt(rng, PERIOD_START, PERIOD_END).date()

        for code, probs in [(DIABETES, (0.003, 0.04, 0.13, 0.24)),
                            (HYPERTENSION, (0.005, 0.08, 0.32, 0.58)),
                            (HYPERLIPIDEMIA, (0.0, 0.05, 0.25, 0.42)),
                            (HEART_FAILURE, (0.0, 0.002, 0.02, 0.08)),
                            (COPD, (0.0, 0.004, 0.04, 0.10)),
                            (ASTHMA, (0.09, 0.07, 0.06, 0.05))]:
            if has(probs):
                p["_cond"][code] = onset()
        if age_i >= 55 and rng.random() < 0.08:
            p["_cond"][rng.choice([OA_KNEE, OA_HIP])] = onset()
        if age_i >= 50 and rng.random() < 0.012:
            p["_cond"][LUNG_CANCER] = random_dt(rng, datetime(2023, 6, 1), datetime(2025, 9, 1)).date()

        # Baselines that make each patient's readings consistent over time.
        p["_sbp"] = rng.gauss(137, 11) if HYPERTENSION in p["_cond"] else rng.gauss(119, 9)
        p["_a1c"] = (min(13.5, max(5.6, rng.gauss(7.7, 1.3))) if DIABETES in p["_cond"]
                     else rng.gauss(5.5, 0.35))

        # Pregnancy and delivery.
        p["_delivery"] = None
        if sex == "F" and 18 <= age_i <= 42 and rng.random() < 0.045:
            p["_delivery"] = random_dt(rng, PERIOD_START + timedelta(days=60), PERIOD_END)
            p["_cond"]["Z34.90"] = (p["_delivery"] - timedelta(days=266)).date()
        return p

    def chronic_count(self, p):
        return sum(1 for c in (DIABETES, HEART_FAILURE, COPD) if c in p["_cond"])

    # Encounters
    def next_encounter_id(self):
        self.enc_seq += 1
        return f"E{self.enc_seq:08d}"

    def add_encounter(self, p, etype, dept, provider, start, end, **extra):
        enc = {
            "encounter_id": self.next_encounter_id(),
            "patient_id": p["patient_id"],
            "encounter_type": etype,
            "department_id": dept,
            "provider_id": provider,
            "start_dttm": start,
            "end_dttm": end,
            "provider_seen_dttm": extra.get("provider_seen"),
            "acuity_level": extra.get("acuity"),
            "admit_source": extra.get("admit_source"),
            "disposition": extra.get("disposition"),
            "is_planned": extra.get("is_planned", ""),
            "source_encounter_id": extra.get("source_encounter_id"),
            "payer_class": p["payer_class"],
        }
        self.encounters.append(enc)
        return enc

    def add_diagnoses(self, enc, p, primary, max_secondary=3):
        self.diagnoses.append({"encounter_id": enc["encounter_id"], "dx_line": 1,
                               "icd10_code": primary, "is_primary": 1})
        line = 2
        for code, onset_date in p["_cond"].items():
            if line > max_secondary + 1:
                break
            if code != primary and onset_date <= enc["start_dttm"].date():
                self.diagnoses.append({"encounter_id": enc["encounter_id"], "dx_line": line,
                                       "icd10_code": code, "is_primary": 0})
                line += 1

    def ed_rate(self, p):
        a = p["_age"]
        base = 0.35 if a < 5 else 0.18 if a < 18 else 0.20 if a < 65 else 0.28 if a < 75 else 0.45
        base += 0.12 * self.chronic_count(p) + (0.05 if HYPERTENSION in p["_cond"] else 0)
        base += {"Medicaid": 0.12, "Self-Pay": 0.08}.get(p["payer_class"], 0)
        return base

    def ed_arrival(self, day_start: datetime) -> datetime:
        hour = self.rng.choices(range(24), HOUR_WEIGHTS)[0]
        return day_start.replace(hour=hour, minute=self.rng.randint(0, 59),
                                 second=self.rng.randint(0, 59))

    def make_ed_visit(self, p, arrival, force_admit=False, forced_dx=None):
        rng = self.rng
        age = age_on(p["birth_date"], arrival)
        frail = age >= 75 or self.chronic_count(p) >= 2
        esi_weights = [3, 22, 50, 20, 5] if frail else [1, 10, 45, 35, 9]
        esi = rng.choices([1, 2, 3, 4, 5], esi_weights)[0]
        if force_admit:
            esi = rng.choice([2, 2, 3, 3, 3])

        crowd = HOUR_WEIGHTS[arrival.hour] / PEAK_HOUR_WEIGHT
        median_d2p = 14 + 26 * crowd
        if arrival.month in (12, 1, 2):
            median_d2p *= 1.2
        if arrival >= PROVIDER_IN_TRIAGE_START:
            median_d2p *= 0.65
        median_d2p *= {1: 0.15, 2: 0.6}.get(esi, 1.0)
        d2p = max(1.0, lognormal(rng, median_d2p, 0.6))

        provider = rng.choice(self.providers_for_unit("D100", arrival))
        # Left without being seen: more likely when the wait is long.
        if not force_admit and esi >= 3 and rng.random() < max(0.0, (d2p - 45) / 300):
            end = arrival + timedelta(minutes=d2p * rng.uniform(0.5, 0.95))
            enc = self.add_encounter(p, "EMERGENCY", "D100", None, arrival, end.replace(microsecond=0),
                                     acuity=esi, admit_source="WALK_IN", disposition="LWBS")
            self.add_diagnoses(enc, p, rng.choice(["R07.9", "R10.9", "R51.9", "J06.9"]), 0)
            return enc, None

        seen = (arrival + timedelta(minutes=d2p)).replace(microsecond=0)
        admit_p = {1: 0.75, 2: 0.45, 3: 0.18, 4: 0.02, 5: 0.005}[esi] + (0.08 if age >= 75 else 0)
        admitted = force_admit or rng.random() < admit_p
        if admitted:
            disposition = "ADMITTED"
            los = d2p + lognormal(rng, 230, 0.4) + lognormal(rng, 110, 0.8)
        else:
            r = rng.random()
            if esi == 1 and r < 0.04:
                disposition = "EXPIRED"
            elif r < 0.015:
                disposition = "TRANSFERRED"
            elif r < 0.03:
                disposition = "LEFT_AMA"
            else:
                disposition = "DISCHARGED"
            los = d2p + lognormal(rng, 95 if esi >= 4 else 150, 0.5)
        end = (arrival + timedelta(minutes=los)).replace(microsecond=0)
        source = "AMBULANCE" if esi <= 2 and rng.random() < 0.6 else "WALK_IN"
        enc = self.add_encounter(p, "EMERGENCY", "D100", provider, arrival, end,
                                 provider_seen=seen, acuity=esi, admit_source=source,
                                 disposition=disposition)
        dx = forced_dx or (self.admit_dx(p, age) if admitted else self.ed_dx(p, age))
        self.add_diagnoses(enc, p, dx, 2)
        if disposition == "EXPIRED":
            p["deceased_dttm"] = end
        return enc, (dx if admitted else None)

    def ed_dx(self, p, age):
        if age < 18:
            return self.rng.choice(["R50.9", "J06.9", "J45.909", "S01.81XA", "S93.401A", "R10.9"])
        return self.rng.choices(["R07.9", "R10.9", "J06.9", "S93.401A", "R51.9", "S01.81XA", "N39.0"],
                                [18, 16, 14, 10, 12, 8, 10])[0]

    def admit_dx(self, p, age):
        rng = self.rng
        if age < 18:
            return rng.choice(["J18.9", "J45.909", "R50.9", "A41.9"])
        options = {"J18.9": 16, "A41.9": 10, "I21.4": 6, "I63.9": 5, "K92.2": 5,
                   "L03.90": 6, "N39.0": 6, "R07.9": 6}
        if HEART_FAILURE in p["_cond"]:
            options["I50.9"] = 30
        if COPD in p["_cond"]:
            options["J44.1"] = 24
        if DIABETES in p["_cond"]:
            options["E11.65"] = 5
            options["E11.10"] = 2
        codes = list(options)
        return rng.choices(codes, [options[c] for c in codes])[0]

    def make_inpatient(self, p, start, source, dx, planned, source_enc=None, esi=None):
        rng = self.rng
        age = age_on(p["birth_date"], start)
        if dx == "O80":
            unit = "D140"
        elif age < 18:
            unit = "D150"
        elif esi == 1 or (dx == "A41.9" and rng.random() < 0.4):
            unit = "D130"
        elif dx in ("I50.9", "I21.4"):
            unit = "D120"
        else:
            unit = "D110"

        median_days = {"D110": 3.4, "D120": 3.0, "D130": 4.8, "D140": 1.8, "D150": 2.3}[unit]
        if dx in (OA_KNEE, OA_HIP):
            median_days = 2.0
        elif dx == "Z51.11":
            median_days = 2.5
        los_days = lognormal(rng, median_days, 0.5) * (1.15 if age >= 75 else 1.0)

        r = rng.random()
        death_p = (0.08 if unit == "D130" else 0.012) + (0.02 if age >= 80 else 0)
        if unit == "D140" or dx in (OA_KNEE, OA_HIP):
            death_p = 0.0005
        snf_p = 0.22 if age >= 75 else 0.10 if age >= 65 else 0.02
        hh_p = 0.12 if age >= 65 else 0.04
        if r < death_p:
            disposition = "EXPIRED"
        elif r < death_p + 0.015:
            disposition = "TRANSFERRED"
        elif r < death_p + 0.025:
            disposition = "LEFT_AMA"
        elif r < death_p + 0.025 + snf_p:
            disposition = "SNF"
        elif r < death_p + 0.025 + snf_p + hh_p:
            disposition = "HOME_HEALTH"
        else:
            disposition = "HOME"

        end_day = (start + timedelta(days=los_days)).date()
        if disposition == "EXPIRED":
            end = start + timedelta(days=los_days)
        else:
            hour = rng.choices(range(9, 18), [3, 6, 10, 14, 16, 15, 13, 10, 6])[0]
            end = datetime(end_day.year, end_day.month, end_day.day, hour, rng.randint(0, 59))
        if end <= start + timedelta(hours=8):
            end = start + timedelta(hours=rng.uniform(8, 30))
        end = end.replace(second=0, microsecond=0)

        pool = self.providers_for_unit(unit, start)
        enc = self.add_encounter(p, "INPATIENT", unit, rng.choice(pool), start, end,
                                 admit_source=source, disposition=disposition,
                                 is_planned=1 if planned else 0,
                                 source_encounter_id=source_enc)
        self.add_diagnoses(enc, p, dx, 4)
        if dx == "O80":
            self.diagnoses.append({"encounter_id": enc["encounter_id"], "dx_line": 9,
                                   "icd10_code": "Z37.0", "is_primary": 0})
        p["_stays"].append((start, end))
        if disposition == "EXPIRED":
            p["deceased_dttm"] = end
        return enc

    def readmission_probability(self, p, enc):
        if enc["department_id"] == "D140":
            return 0.01
        prob = 0.07
        prob += 0.10 if HEART_FAILURE in p["_cond"] else 0
        prob += 0.06 if COPD in p["_cond"] else 0
        prob += 0.02 if DIABETES in p["_cond"] else 0
        prob += 0.04 if age_on(p["birth_date"], enc["end_dttm"]) >= 75 else 0
        prob += 0.04 if enc["disposition"] == "SNF" else 0
        if enc["end_dttm"] >= TRANSITION_CALLS_START:
            # Strong enough to stand out from chance readmissions with ~600 index stays after July 2025.
            prob *= 0.5
        return prob

    def simulate_acute_care(self, p):
        """Walk the patient's ED visits and admissions in time order."""
        rng = self.rng
        heap, seq = [], 0

        def push(when, kind, data=None):
            nonlocal seq
            seq += 1
            heapq.heappush(heap, (when, seq, kind, data or {}))

        years = (PERIOD_END - PERIOD_START).days / 365.25
        for _ in range(poisson(rng, self.ed_rate(p) * years)):
            day = random_dt(rng, PERIOD_START, PERIOD_END - timedelta(days=1)).replace(
                hour=0, minute=0, second=0)
            push(self.ed_arrival(day), "ED")
        for oa in (OA_KNEE, OA_HIP):
            if oa in p["_cond"] and rng.random() < 0.25:
                day = random_dt(rng, PERIOD_START, PERIOD_END)
                push(day.replace(hour=6, minute=30, second=0), "ELECTIVE", {"dx": oa})
        if LUNG_CANCER in p["_cond"]:
            first = max(PERIOD_START, datetime.combine(p["_cond"][LUNG_CANCER], datetime.min.time()))
            for cycle in range(rng.randint(4, 6)):
                when = (first + timedelta(days=21 * cycle + rng.randint(0, 3))).replace(
                    hour=7, minute=0, second=0)
                push(when, "ELECTIVE", {"dx": "Z51.11"})
        if p["_delivery"]:
            push(p["_delivery"], "BIRTH")

        busy_until = None
        while heap:
            when, _, kind, data = heapq.heappop(heap)
            if when >= PERIOD_END or (p["deceased_dttm"] and when >= p["deceased_dttm"]):
                continue
            if busy_until and when < busy_until:
                continue
            if kind == "ED":
                ed, admit_dx = self.make_ed_visit(p, when, data.get("force_admit", False),
                                                  data.get("dx"))
                if not admit_dx:
                    continue
                ip = self.make_inpatient(p, ed["end_dttm"], "EMERGENCY", admit_dx, False,
                                         ed["encounter_id"], ed["acuity_level"])
            elif kind == "ELECTIVE":
                ip = self.make_inpatient(p, when, "ELECTIVE", data["dx"], True)
            else:
                ip = self.make_inpatient(p, when, "DIRECT", "O80", False)
            busy_until = ip["end_dttm"]

            if ip["disposition"] in ("HOME", "HOME_HEALTH", "SNF") and \
                    rng.random() < self.readmission_probability(p, ip):
                days = min(29, 1 + int(rng.expovariate(1 / 9)))
                day = (ip["end_dttm"] + timedelta(days=days)).replace(hour=0, minute=0, second=0)
                related = self.admit_dx(p, age_on(p["birth_date"], day))
                push(self.ed_arrival(day), "ED", {"force_admit": True, "dx": related})

    # Clinic appointments, outpatient visits, vitals and labs
    def op_rate(self, p):
        a = p["_age"]
        rate = 6.0 if a < 2 else 1.5 if a < 18 else 1.8 if a < 65 else 3.0
        rate += 1.5 * self.chronic_count(p) + (0.5 if HYPERTENSION in p["_cond"] else 0)
        if p["pcp_provider_id"] is None:
            rate *= 0.5
        return rate

    def choose_service(self, p, when):
        """Return (department_id, provider_id, service) for an appointment."""
        rng = self.rng
        options = [("PCP", 1.0)]
        if DIABETES in p["_cond"] and p["_age"] >= 18:
            options.append(("ENDO", 0.3))
        if HEART_FAILURE in p["_cond"] or (HYPERTENSION in p["_cond"] and p["_age"] >= 50):
            options.append(("CARDIO", 0.25))
        service = rng.choices([o[0] for o in options], [o[1] for o in options])[0]
        if service == "ENDO":
            provider = rng.choice(self.providers_in_dept("D600", when))
        elif service == "CARDIO":
            provider = rng.choice(self.providers_in_dept("D400", when))
        elif p["pcp_provider_id"]:
            provider = p["pcp_provider_id"]
        else:
            home = "D300" if p["_age"] < 18 else "D200"
            provider = rng.choice(self.providers_in_dept(home, when))
        return self.provider_dept(provider, when), provider, service

    def appointment_slots(self, p):
        """Return (appt_dttm, service hint) pairs, sorted by time, for routine and prenatal visits."""
        rng = self.rng
        span_years = (SCHEDULE_END - PERIOD_START).days / 365.25
        slots = []
        for _ in range(poisson(rng, self.op_rate(p) * span_years)):
            slots.append((random_dt(rng, PERIOD_START, SCHEDULE_END), None))
        if p["_delivery"]:
            for weeks_before in (34, 30, 26, 22, 18, 14, 10, 6, 4, 2):
                slots.append((p["_delivery"] - timedelta(weeks=weeks_before), "PRENATAL"))
            slots.append((p["_delivery"] + timedelta(weeks=6), "POSTPARTUM"))
        result = []
        for when, hint in slots:
            if not (PERIOD_START <= when < SCHEDULE_END):
                continue
            while when.weekday() >= 5:
                when += timedelta(days=1)
            minutes = 8 * 60 + 20 * rng.randint(0, 25)
            result.append((when.replace(hour=minutes // 60, minute=minutes % 60, second=0), hint))
        result.sort(key=lambda x: x[0])
        return result

    def simulate_appointments(self, p):
        rng = self.rng
        seen_departments = []
        last_a1c = None
        for appt_dttm, hint in self.appointment_slots(p):
            if hint in ("PRENATAL", "POSTPARTUM"):
                provider = rng.choice(self.providers_in_dept("D500", appt_dttm))
                dept, service = "D500", hint
            else:
                dept, provider, service = self.choose_service(p, appt_dttm)

            if hint:
                visit_type = hint
            elif dept not in seen_departments:
                visit_type = "NEW"
            elif service == "PCP" and rng.random() < 0.3:
                visit_type = "WELL_VISIT"
            else:
                visit_type = "FOLLOW_UP"
            if dept not in seen_departments:
                seen_departments.append(dept)

            if rng.random() < 0.05:
                lead = 0.0
            else:
                lead = lognormal(rng, 21 if visit_type == "NEW" else 14, 0.6)
            made = appt_dttm - timedelta(days=lead)
            made = made.replace(hour=rng.randint(7, 17), minute=rng.randint(0, 59), second=0)
            if made > appt_dttm:
                made = appt_dttm - timedelta(minutes=rng.randint(30, 120))
            if made > EXTRACT_DTTM:
                continue   # not booked yet when the extract ran

            self.appt_seq += 1
            appt = {"appointment_id": f"A{self.appt_seq:08d}", "patient_id": p["patient_id"],
                    "provider_id": provider, "department_id": dept, "visit_type": visit_type,
                    "made_dttm": made, "appt_dttm": appt_dttm, "appt_status": None,
                    "cancel_dttm": None, "cancel_reason": None, "checkin_dttm": None,
                    "encounter_id": None}
            self.appointments.append(appt)

            death = p["deceased_dttm"]
            stay = next(((s, e) for s, e in p["_stays"] if s <= appt_dttm <= e), None)
            if death and appt_dttm > death:
                cancel = death + (appt_dttm - death) * rng.uniform(0.1, 0.9)
                if cancel > EXTRACT_DTTM:
                    appt["appt_status"] = "SCHEDULED"
                    continue
                appt.update(appt_status="CANCELLED", cancel_reason="PATIENT_DECEASED",
                            cancel_dttm=max(cancel, made).replace(microsecond=0))
                continue
            if appt_dttm >= EXTRACT_DTTM:
                appt["appt_status"] = "SCHEDULED"
                continue
            if stay:
                appt.update(appt_status="CANCELLED", cancel_reason="PATIENT_ADMITTED",
                            cancel_dttm=max(stay[0], made) + timedelta(hours=2))
                continue

            if rng.random() < 0.10:
                reason = rng.choices(["PATIENT_REQUEST", "PROVIDER_UNAVAILABLE", "SCHEDULING_ERROR",
                                      "WEATHER"], [70, 18, 8, 4])[0]
                cancel = made + (appt_dttm - made) * rng.uniform(0.05, 1.0)
                appt.update(appt_status="CANCELLED", cancel_reason=reason,
                            cancel_dttm=min(cancel, appt_dttm - timedelta(minutes=15)).replace(microsecond=0))
                appt["cancel_dttm"] = max(appt["cancel_dttm"], made)
                continue

            age = age_on(p["birth_date"], appt_dttm)
            no_show = 0.06 + 0.003 * min(lead, 45)
            no_show += {"Medicaid": 0.06, "Self-Pay": 0.05}.get(p["payer_class"], 0)
            no_show += 0.03 if 18 <= age < 35 else 0
            no_show += 0.02 if visit_type == "NEW" else 0
            no_show += 0.01 if appt_dttm.weekday() == 0 else 0
            if appt_dttm >= TEXT_REMINDERS_START:
                no_show *= 0.75
            if rng.random() < no_show:
                appt["appt_status"] = "NO_SHOW"
                continue

            checkin = appt_dttm - timedelta(minutes=rng.randint(0, 20))
            end = appt_dttm + timedelta(minutes=round(lognormal(rng, 30, 0.3)))
            enc = self.add_encounter(p, "OUTPATIENT", dept, provider, checkin, end,
                                     admit_source="SCHEDULED", disposition="COMPLETED")
            appt.update(appt_status="COMPLETED", checkin_dttm=checkin,
                        encounter_id=enc["encounter_id"])
            last_a1c = self.outpatient_clinical(p, enc, service, visit_type, age, last_a1c)

    def outpatient_clinical(self, p, enc, service, visit_type, age, last_a1c):
        rng = self.rng
        cond = p["_cond"]
        # Primary diagnosis for the visit.
        if service == "PRENATAL":
            dx = "Z34.90"
        elif service == "POSTPARTUM":
            dx = "Z00.00"
        elif service == "ENDO":
            dx = "E11.65" if p["_a1c"] > 9 else DIABETES
        elif service == "CARDIO":
            dx = HEART_FAILURE if HEART_FAILURE in cond else HYPERTENSION
        elif visit_type == "WELL_VISIT":
            dx = "Z00.129" if age < 18 else "Z00.00"
        else:
            chronic = [c for c in (DIABETES, HYPERTENSION, HYPERLIPIDEMIA, COPD, HEART_FAILURE, ASTHMA)
                       if c in cond and cond[c] <= enc["start_dttm"].date()]
            if chronic and rng.random() < 0.65:
                dx = rng.choice(chronic)
            else:
                dx = rng.choice(["J06.9", "N39.0", "R51.9", "R10.9"])
        self.add_diagnoses(enc, p, dx, 3)

        # Blood pressure for adults; sometimes a repeat reading the same visit.
        if age >= 18 and rng.random() < 0.92:
            readings = 2 if rng.random() < 0.12 else 1
            taken = enc["start_dttm"] + timedelta(minutes=rng.randint(3, 10))
            sbp = p["_sbp"] + rng.gauss(0, 8)
            for n in range(readings):
                if n == 1:
                    sbp -= rng.uniform(0, 9)
                    taken += timedelta(minutes=rng.randint(8, 15))
                dbp = 0.55 * sbp + rng.gauss(8, 6)
                self.vital_seq += 1
                self.vitals.append({"vital_id": f"V{self.vital_seq:09d}",
                                    "encounter_id": enc["encounter_id"],
                                    "patient_id": p["patient_id"], "taken_dttm": taken,
                                    "systolic_bp": round(sbp), "diastolic_bp": round(dbp),
                                    "heart_rate": round(rng.gauss(76, 10))})

        # HbA1c: diabetics roughly quarterly; some screening for adults 45+.
        test = False
        if DIABETES in cond and age >= 18 and service in ("PCP", "ENDO"):
            due = last_a1c is None or (enc["start_dttm"] - last_a1c).days > 80
            test = due and rng.random() < 0.75
        elif age >= 45 and visit_type == "WELL_VISIT" and rng.random() < 0.25:
            test = True
        if test:
            value = round(min(15.0, max(4.5, p["_a1c"] + rng.gauss(0, 0.4))), 1)
            self.lab_seq += 1
            self.labs.append({"lab_result_id": f"R{self.lab_seq:09d}",
                              "encounter_id": enc["encounter_id"], "patient_id": p["patient_id"],
                              "loinc_code": "4548-4", "test_name": "Hemoglobin A1c",
                              "result_value": f"{value:.1f}", "result_unit": "%",
                              "result_dttm": enc["start_dttm"] + timedelta(hours=rng.randint(2, 26))})
            return enc["start_dttm"]
        return last_a1c

    # Run
    def run(self, inject_defects=True):
        for i in range(1, self.n_patients + 1):
            p = self.make_patient(i)
            self.simulate_acute_care(p)
            self.simulate_appointments(p)
            self.patients.append(p)
            for code, onset_date in p["_cond"].items():
                self.conditions.append({"patient_id": p["patient_id"], "icd10_code": code,
                                        "onset_date": onset_date})
        self.add_test_patients()
        self.encounters.sort(key=lambda e: e["encounter_id"])
        if inject_defects:
            self.inject_defects()

    def add_test_patients(self):
        """Operational systems contain test records; the ETL must exclude them."""
        for n in range(1, 6):
            pid = f"P99{n:05d}"
            self.patients.append({
                "patient_id": pid, "mrn": f"ZZTEST{n:04d}", "first_name": "ZZTEST",
                "last_name": f"PATIENT{n}", "sex": "F" if n % 2 else "M",
                "birth_date": date(1980, 1, n), "race": "Unknown",
                "ethnicity": "Not Hispanic or Latino", "payer_class": "Commercial",
                "postal_code": "00011", "pcp_provider_id": "PRV017", "deceased_dttm": None})
            self.defects.append(("patients", pid, "TEST_PATIENT", "EXCLUDE"))

    def inject_defects(self):
        """Inject a small, recorded set of realistic data-quality problems."""
        rng = self.rng
        real_patients = [p for p in self.patients if not p["patient_id"].startswith("P99")]

        picks = rng.sample(real_patients, 9)   # distinct patients for each defect
        for p in picks[6:]:
            self.patients.append(dict(p))
            self.defects.append(("patients", p["patient_id"], "DUPLICATE_ROW", "DEDUPE"))
        sample = picks[:6]
        for p in sample[:2]:
            p["birth_date"] = None
            self.defects.append(("patients", p["patient_id"], "MISSING_BIRTH_DATE", "REJECT"))
        future = sample[2]
        future["birth_date"] = date(2027, 5, 1)
        self.defects.append(("patients", future["patient_id"], "FUTURE_BIRTH_DATE", "REJECT"))
        for p in sample[3:5]:
            p["sex"] = "Q"
            self.defects.append(("patients", p["patient_id"], "INVALID_SEX_CODE", "REJECT"))
        rejected_patients = {p["patient_id"] for p in sample[:5]}

        # Encounters: only outpatient visits with no lab results are altered, so
        # the clinical measures are not silently distorted.
        lab_encs = {lab["encounter_id"] for lab in self.labs}
        op = [e for e in self.encounters if e["encounter_type"] == "OUTPATIENT"
              and e["encounter_id"] not in lab_encs and e["patient_id"] not in rejected_patients]
        picks = rng.sample(op, 7)
        for e in picks[:3]:
            e["start_dttm"], e["end_dttm"] = e["end_dttm"], e["start_dttm"]
            self.defects.append(("encounters", e["encounter_id"], "END_BEFORE_START", "REJECT"))
        for e in picks[3:5]:
            e["patient_id"] = "P8888888"
            self.defects.append(("encounters", e["encounter_id"], "ORPHAN_PATIENT", "REJECT"))
        for e in picks[5:7]:
            e["department_id"] = "D999"
            self.defects.append(("encounters", e["encounter_id"], "UNKNOWN_DEPARTMENT", "REJECT"))

        # Appointments: messy status text that the ETL standardises.
        variants = {"COMPLETED": [" Completed ", "completed"], "NO_SHOW": ["no show", "No-Show", "NOSHOW"],
                    "CANCELLED": ["Canceled", "cancelled "]}
        appts = [a for a in self.appointments if a["appt_status"] in variants
                 and a["patient_id"] not in rejected_patients]
        for a in rng.sample(appts, 25):
            a["appt_status"] = rng.choice(variants[a["appt_status"]])
            self.defects.append(("appointments", a["appointment_id"], "NONSTANDARD_STATUS", "CLEANSE"))
        for a in rng.sample(appts, 2):
            self.appointments.append(dict(a))
            self.defects.append(("appointments", a["appointment_id"], "DUPLICATE_ROW", "DEDUPE"))

        # Lab results: wrong unit (convertible) and non-numeric text (rejected).
        labs = [lab for lab in self.labs if lab["patient_id"] not in rejected_patients]
        picks = rng.sample(labs, 5)
        for lab in picks[:3]:
            # Inverse of the NGSP master equation, NGSP% = 0.09148 * IFCC + 2.152
            # (https://ngsp.org/ifccngsp.asp), to produce a unit-inconsistent source row.
            ngsp = float(lab["result_value"])
            lab["result_value"] = f"{(ngsp - 2.152) / 0.09148:.0f}"
            lab["result_unit"] = "mmol/mol"
            self.defects.append(("lab_results", lab["lab_result_id"], "IFCC_UNIT", "CLEANSE"))
        for lab in picks[3:5]:
            lab["result_value"] = "see note"
            self.defects.append(("lab_results", lab["lab_result_id"], "NON_NUMERIC_RESULT", "REJECT"))

        # Vitals: physiologically impossible blood pressure.
        vit = [v for v in self.vitals if v["patient_id"] not in rejected_patients]
        for v, bad in zip(rng.sample(vit, 4), [0, 0, 400, 410]):
            v["systolic_bp"] = bad
            self.defects.append(("vitals", v["vital_id"], "IMPLAUSIBLE_BP", "REJECT"))

    # Output
    def write(self, out: Path):
        out.mkdir(parents=True, exist_ok=True)
        def records(columns, rows):
            return [dict(zip(columns, r)) for r in rows]

        locations = ["location_id", "location_name", "location_type", "city", "staffed_beds"]
        departments = ["department_id", "department_name", "location_id", "specialty",
                       "department_type", "staffed_beds"]
        providers = ["provider_id", "first_name", "last_name", "credential", "specialty",
                     "hire_date", "term_date"]
        history = ["provider_id", "department_id", "effective_from", "effective_to"]
        icd10 = ["icd10_code", "description", "category"]
        defects = ["table_name", "record_key", "defect_type", "expected_action"]
        files = {
            "locations.csv": (locations, records(locations, ref.LOCATIONS)),
            "departments.csv": (departments, records(departments, ref.DEPARTMENTS)),
            "providers.csv": (providers, records(providers, ref.PROVIDERS)),
            "provider_department_history.csv": (history, records(history, self.provider_history)),
            "icd10_codes.csv": (icd10, records(icd10, ref.ICD10)),
            "patients.csv": (["patient_id", "mrn", "first_name", "last_name", "sex", "birth_date",
                              "race", "ethnicity", "payer_class", "postal_code", "pcp_provider_id",
                              "deceased_dttm"], self.patients),
            "patient_conditions.csv": (["patient_id", "icd10_code", "onset_date"], self.conditions),
            "appointments.csv": (["appointment_id", "patient_id", "provider_id", "department_id",
                                  "visit_type", "made_dttm", "appt_dttm", "appt_status",
                                  "cancel_dttm", "cancel_reason", "checkin_dttm", "encounter_id"],
                                 self.appointments),
            "encounters.csv": (["encounter_id", "patient_id", "encounter_type", "department_id",
                                "provider_id", "start_dttm", "end_dttm", "provider_seen_dttm",
                                "acuity_level", "admit_source", "disposition", "is_planned",
                                "source_encounter_id", "payer_class"], self.encounters),
            "diagnoses.csv": (["encounter_id", "dx_line", "icd10_code", "is_primary"], self.diagnoses),
            "vitals.csv": (["vital_id", "encounter_id", "patient_id", "taken_dttm", "systolic_bp",
                            "diastolic_bp", "heart_rate"], self.vitals),
            "lab_results.csv": (["lab_result_id", "encounter_id", "patient_id", "loinc_code",
                                 "test_name", "result_value", "result_unit", "result_dttm"],
                                self.labs),
            "_defect_manifest.csv": (defects, records(defects, self.defects)),
        }
        manifest = {"generator_version": GENERATOR_VERSION, "seed": self.seed,
                    "patients_requested": self.n_patients,
                    "activity_period": [fmt_dt(PERIOD_START.date()), fmt_dt(PERIOD_END.date())],
                    "extract_dttm": fmt_dt(EXTRACT_DTTM), "files": {}}
        for name, (columns, rows) in files.items():
            path = out / name
            with path.open("w", newline="", encoding="utf-8") as fh:
                writer = csv.writer(fh, lineterminator="\n")
                writer.writerow(columns)
                for row in rows:
                    writer.writerow(["" if row.get(c) is None else fmt_dt(row[c])
                                     if isinstance(row.get(c), (date, datetime)) else row[c]
                                     for c in columns])
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            manifest["files"][name] = {"rows": len(rows), "sha256": digest}
        (out / "_extract_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
        return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "data" / "raw"))
    parser.add_argument("--seed", type=int, default=20260101)
    parser.add_argument("--patients", type=int, default=30000)
    parser.add_argument("--no-defects", action="store_true")
    args = parser.parse_args()

    gen = Generator(args.seed, args.patients)
    gen.run(inject_defects=not args.no_defects)
    manifest = gen.write(Path(args.out))
    width = max(len(n) for n in manifest["files"])
    print(f"Seed {args.seed}, {args.patients} patients -> {args.out}")
    for name, info in manifest["files"].items():
        print(f"  {name:<{width}}  {info['rows']:>9,} rows")


if __name__ == "__main__":
    main()
