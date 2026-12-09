"""
Reference data for the fictional Jem Valley Health system.

Every organisation, place and person here is invented. Diagnosis codes are
real, publicly published ICD-10-CM codes, used only as a code list. LOINC
4548-4 is the public code for haemoglobin A1c.

Sources:
    ICD-10-CM: CDC/NCHS official guidelines,
        https://ftp.cdc.gov/pub/health_statistics/nchs/publications/ICD10CM/2026/ICD-10-CM-October-2025-Guidelines.pdf
        (descriptions here are shortened by hand, not an official extract)
    LOINC 4548-4: https://loinc.org/4548-4
Organisations, people, staffing and the postal-code scheme are invented.
"""
from datetime import date

# location_id, location_name, location_type, city, staffed_beds
LOCATIONS = [
    ("L01", "Jem Valley Medical Center", "HOSPITAL", "Jem Valley", 150),
    ("L02", "Northgate Family Medicine Clinic", "CLINIC", "Northgate", 0),
    ("L03", "Eastbrook Pediatrics Clinic", "CLINIC", "Eastbrook", 0),
    ("L04", "Southfield Heart & Internal Medicine Clinic", "CLINIC", "Southfield", 0),
    ("L05", "Westmere Women's Health Clinic", "CLINIC", "Westmere", 0),
]

# department_id, department_name, location_id, specialty, department_type, staffed_beds
DEPARTMENTS = [
    ("D100", "Emergency Department", "L01", "Emergency Medicine", "EMERGENCY", 0),
    ("D110", "Medical-Surgical Unit 3 West", "L01", "Hospital Medicine", "INPATIENT", 60),
    ("D120", "Cardiac Telemetry Unit 4 East", "L01", "Cardiology", "INPATIENT", 30),
    ("D130", "Intensive Care Unit", "L01", "Critical Care", "INPATIENT", 16),
    ("D140", "Labor & Delivery / Maternity", "L01", "Obstetrics", "INPATIENT", 24),
    ("D150", "Pediatric Unit", "L01", "Pediatrics", "INPATIENT", 20),
    ("D200", "Northgate Family Medicine", "L02", "Family Medicine", "OUTPATIENT", 0),
    ("D300", "Eastbrook Pediatrics", "L03", "Pediatrics", "OUTPATIENT", 0),
    ("D400", "Southfield Cardiology", "L04", "Cardiology", "OUTPATIENT", 0),
    ("D410", "Southfield Internal Medicine", "L04", "Internal Medicine", "OUTPATIENT", 0),
    ("D500", "Westmere Women's Health", "L05", "Obstetrics & Gynecology", "OUTPATIENT", 0),
    ("D600", "Endocrinology Clinic", "L01", "Endocrinology", "OUTPATIENT", 0),
]

# provider_id, first, last, credential, specialty, hire_date, term_date
PROVIDERS = [
    ("PRV001", "Amara", "Quinlan", "MD", "Emergency Medicine", date(2016, 7, 1), None),
    ("PRV002", "Tobias", "Wren", "MD", "Emergency Medicine", date(2018, 8, 15), None),
    ("PRV003", "Lena", "Okafor", "DO", "Emergency Medicine", date(2019, 1, 7), None),
    ("PRV004", "Marcus", "Delacroix", "MD", "Emergency Medicine", date(2020, 3, 2), None),
    ("PRV005", "Priya", "Halvorsen", "MD", "Emergency Medicine", date(2021, 9, 13), None),
    ("PRV006", "Jonah", "Castellan", "PA", "Emergency Medicine", date(2022, 5, 23), None),
    ("PRV007", "Sofia", "Brennick", "MD", "Hospital Medicine", date(2015, 10, 1), None),
    ("PRV008", "Elias", "Moravec", "MD", "Hospital Medicine", date(2017, 6, 12), None),
    ("PRV009", "Nadia", "Sorensen", "MD", "Hospital Medicine", date(2019, 7, 1), None),
    ("PRV010", "Caleb", "Ashworth", "MD", "Hospital Medicine", date(2021, 2, 15), None),
    ("PRV011", "Imani", "Treadwell", "NP", "Hospital Medicine", date(2022, 11, 7), None),
    ("PRV012", "Victor", "Lindqvist", "MD", "Critical Care", date(2014, 4, 1), None),
    ("PRV013", "Hana", "Petrakis", "MD", "Critical Care", date(2020, 8, 3), None),
    ("PRV014", "Rafael", "Ingram", "MD", "Cardiology", date(2013, 9, 9), None),
    ("PRV015", "Celeste", "Vandermeer", "MD", "Cardiology", date(2017, 1, 16), None),
    ("PRV016", "Dmitri", "Achebe", "MD", "Cardiology", date(2021, 6, 1), None),
    ("PRV017", "Grace", "Holloway", "MD", "Family Medicine", date(2012, 8, 1), None),
    ("PRV018", "Owen", "Takahashi", "MD", "Family Medicine", date(2016, 3, 14), None),
    ("PRV019", "Leila", "Fairbanks", "MD", "Family Medicine", date(2019, 10, 1), None),
    ("PRV020", "Mateo", "Rinaldi", "NP", "Family Medicine", date(2020, 1, 6), None),
    ("PRV021", "Ruth", "Abernathy", "MD", "Internal Medicine", date(2011, 5, 2), None),
    ("PRV022", "Samuel", "Nakamura", "MD", "Internal Medicine", date(2018, 9, 4), None),
    ("PRV023", "Yara", "Kowalczyk", "PA", "Internal Medicine", date(2022, 2, 28), None),
    ("PRV024", "Benjamin", "Osei", "MD", "Pediatrics", date(2014, 7, 21), None),
    ("PRV025", "Clara", "Montague", "MD", "Pediatrics", date(2017, 8, 7), None),
    ("PRV026", "Felix", "Arceneaux", "MD", "Pediatrics", date(2020, 6, 15), None),
    ("PRV027", "Ines", "Whitlock", "NP", "Pediatrics", date(2023, 1, 9), None),
    ("PRV028", "Aurora", "Kilbride", "MD", "Obstetrics & Gynecology", date(2015, 2, 2), None),
    ("PRV029", "Desmond", "Varga", "MD", "Obstetrics & Gynecology", date(2019, 4, 15), None),
    ("PRV030", "Maren", "Ellison", "CNM", "Obstetrics & Gynecology", date(2021, 10, 4), None),
    ("PRV031", "Theo", "Banerjee", "MD", "Endocrinology", date(2016, 11, 1), None),
    ("PRV032", "Juniper", "Szabo", "NP", "Endocrinology", date(2024, 9, 1), None),
]

# Department assignment history (drives the type-2 slowly changing dimension).
# PRV020 moves from Northgate Family Medicine to Southfield Internal Medicine.
# provider_id, department_id, effective_from, effective_to (None = current)
PROVIDER_DEPT_HISTORY_OVERRIDES = {
    "PRV020": [("D200", date(2020, 1, 6), date(2025, 6, 30)),
               ("D410", date(2025, 7, 1), None)],
}
HOME_DEPT_BY_SPECIALTY = {
    "Emergency Medicine": "D100",
    "Hospital Medicine": "D110",
    "Critical Care": "D130",
    "Cardiology": "D400",
    "Family Medicine": "D200",
    "Internal Medicine": "D410",
    "Pediatrics": "D300",
    "Obstetrics & Gynecology": "D500",
    "Endocrinology": "D600",
}

# Which specialties staff each inpatient / ED unit.
UNIT_STAFFING = {
    "D100": ["Emergency Medicine"],
    "D110": ["Hospital Medicine"],
    "D120": ["Hospital Medicine", "Cardiology"],
    "D130": ["Critical Care"],
    "D140": ["Obstetrics & Gynecology"],
    "D150": ["Pediatrics"],
}

# code, description, category
ICD10 = [
    ("E11.9", "Type 2 diabetes mellitus without complications", "Endocrine"),
    ("E11.65", "Type 2 diabetes mellitus with hyperglycemia", "Endocrine"),
    ("E11.10", "Type 2 diabetes mellitus with ketoacidosis without coma", "Endocrine"),
    ("E78.5", "Hyperlipidemia, unspecified", "Endocrine"),
    ("I10", "Essential (primary) hypertension", "Circulatory"),
    ("I50.9", "Heart failure, unspecified", "Circulatory"),
    ("I21.4", "Non-ST elevation (NSTEMI) myocardial infarction", "Circulatory"),
    ("I63.9", "Cerebral infarction, unspecified", "Circulatory"),
    ("J44.9", "Chronic obstructive pulmonary disease, unspecified", "Respiratory"),
    ("J44.1", "Chronic obstructive pulmonary disease with (acute) exacerbation", "Respiratory"),
    ("J18.9", "Pneumonia, unspecified organism", "Respiratory"),
    ("J06.9", "Acute upper respiratory infection, unspecified", "Respiratory"),
    ("J45.909", "Unspecified asthma, uncomplicated", "Respiratory"),
    ("A41.9", "Sepsis, unspecified organism", "Infectious"),
    ("L03.90", "Cellulitis, unspecified", "Skin"),
    ("N39.0", "Urinary tract infection, site not specified", "Genitourinary"),
    ("K92.2", "Gastrointestinal hemorrhage, unspecified", "Digestive"),
    ("R07.9", "Chest pain, unspecified", "Symptoms"),
    ("R10.9", "Unspecified abdominal pain", "Symptoms"),
    ("R51.9", "Headache, unspecified", "Symptoms"),
    ("R50.9", "Fever, unspecified", "Symptoms"),
    ("S93.401A", "Sprain of unspecified ligament of right ankle, initial encounter", "Injury"),
    ("S01.81XA", "Laceration without foreign body of other part of head, initial encounter", "Injury"),
    ("M17.11", "Unilateral primary osteoarthritis, right knee", "Musculoskeletal"),
    ("M16.11", "Unilateral primary osteoarthritis, right hip", "Musculoskeletal"),
    ("C34.90", "Malignant neoplasm of unspecified part of unspecified bronchus or lung", "Neoplasm"),
    ("Z51.11", "Encounter for antineoplastic chemotherapy", "Factors"),
    ("Z00.00", "Encounter for general adult medical examination without abnormal findings", "Factors"),
    ("Z00.129", "Encounter for routine child health examination without abnormal findings", "Factors"),
    ("Z34.90", "Encounter for supervision of normal pregnancy, unspecified, unspecified trimester", "Pregnancy"),
    ("O80", "Encounter for full-term uncomplicated delivery", "Pregnancy"),
    ("Z37.0", "Single live birth", "Pregnancy"),
]

# Invented service-area postal codes. They start with 000, which is not a
# real US ZIP prefix, so no record can be tied to a real neighbourhood.
SERVICE_AREA_ZIPS = ["00011", "00012", "00013", "00014", "00015", "00016",
                     "00021", "00022", "00023", "00031", "00032", "00041"]
ZIP_WEIGHTS = [14, 12, 10, 9, 8, 6, 9, 8, 6, 7, 6, 5]

FIRST_NAMES_F = ["Ada", "Beatrix", "Camila", "Daphne", "Elena", "Fiona", "Greta",
                 "Hazel", "Iris", "Jade", "Keira", "Lucia", "Mabel", "Nora",
                 "Olive", "Paloma", "Rosa", "Selma", "Tessa", "Una", "Vera",
                 "Willa", "Xiomara", "Yvette", "Zara", "Alma", "Bianca", "Cora",
                 "Delia", "Esme"]
FIRST_NAMES_M = ["Abel", "Bruno", "Cyrus", "Dorian", "Emil", "Flynn", "Gideon",
                 "Hugo", "Ivan", "Jasper", "Kenji", "Linus", "Milo", "Nico",
                 "Oscar", "Pablo", "Quentin", "Rhys", "Silas", "Tomas", "Ulric",
                 "Vince", "Wade", "Xander", "Yusuf", "Zane", "Arlo", "Basil",
                 "Cassius", "Dante"]
LAST_NAMES = ["Abara", "Bellweather", "Corrigan", "Dunmore", "Eastvale", "Fenwick",
              "Galloway", "Hartigan", "Ivers", "Jessop", "Kearney", "Lockridge",
              "Marchetti", "Northcott", "Oyelaran", "Pembrook", "Quarles",
              "Ravenscroft", "Stroud", "Thistlewood", "Underhill", "Valcourt",
              "Westergaard", "Yarrow", "Zelinski", "Amberley", "Birchall",
              "Cranston", "Dovecote", "Ellwood", "Farrington", "Glenister",
              "Holbrook", "Inglewood", "Juniper", "Kingsley", "Larkspur",
              "Merriweather", "Nettleton", "Oakhurst"]

RACES = ["White", "Black or African American", "Asian",
         "American Indian or Alaska Native",
         "Native Hawaiian or Other Pacific Islander", "Multiple", "Unknown"]
RACE_WEIGHTS = [58, 14, 7, 1.5, 0.5, 6, 13]
