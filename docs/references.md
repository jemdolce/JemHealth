# References

Throughout the project I researched healthcare reporting practices, database architecture, data-engineering techniques and visualization principles, and used those sources to inform the design and implementation. The references below document the external concepts, methods and guidance associated with JemHealth, organized by component. Healthcare definitions have been adapted for a synthetic learning environment; project-specific simulation assumptions and simplified measures are distinguished from established standards.

## Healthcare reporting architecture

| Source | How it relates to JemHealth |
|---|---|
| Vanderbilt University Medical Center, [Epic data resources](https://www.vumc.org/vclic/node/194) | Public description of Epic's two-tier reporting design (a relational Clarity copy and a dimensional Caboodle warehouse). This is the inspiration for the "Clarity-style" and "Caboodle-style" naming. It is a third-party description of the pattern, not Epic's own documentation; JemHealth uses no Epic software or data. |
| Penn Medicine, [Epic Clarity data warehousing](https://www.med.upenn.edu/dac/epic-clarity-data-warehousing.html) | How a live system is copied into a reporting database, the model for the clarity and caboodle layers. |
| Folio3, [Epic Caboodle guide](https://digitalhealth.folio3.com/blog/guide-to-epic-caboodle/) and Mindbowser, [Epic Clarity guide](https://www.mindbowser.com/understanding-epic-clarity/) | Secondary explanations of the Chronicles to Clarity to Caboodle flow and the one-day lag. |

## Clinical terminology and standards

| Source | How it relates to JemHealth |
|---|---|
| CDC NCHS, [ICD-10-CM files](https://www.cdc.gov/nchs/icd/icd-10-cm/files.html) | The diagnosis codes used in `generator/reference_data.py` and `caboodle.dim_diagnosis`. Only a small code list is used, not the full set. |
| LOINC / Regenstrief, [getting started](https://loinc.org/get-started/03.html) | Identifies lab tests and observations by code (4548-4 is HbA1c, 8480-6 is systolic blood pressure). |
| NGSP, [IFCC standardization of HbA1c](https://ngsp.org/ifccngsp.asp) | The unit conversion `NGSP % = 0.09148 × IFCC mmol/mol + 2.152` used by the `IFCC_UNIT` rule and the generator. |

## Synthetic data generation

| Source | How it relates to JemHealth |
|---|---|
| MITRE, [Synthea](https://synthetichealth.github.io/synthea/) | Background on synthetic patient generation. A custom generator was written instead, so known defects and designed scenario effects could be planted. |
| Walonoski et al., [JAMIA paper on Synthea](https://academic.oup.com/jamia/article/25/3/230/4098271) | Synthetic patient records as accepted practice for development and teaching. |
| Knuth, *The Art of Computer Programming*, Vol. 2 | The Poisson sampling method used in `generator/generate.py` (`poisson()`) for event counts such as ED and outpatient visits. |

## Healthcare measures

| Source | How it relates to JemHealth |
|---|---|
| AHRQ, [Emergency Severity Index handbook](https://webarchive.library.unt.edu/eot2008/20090826214214/http:/www.ahrq.gov/research/esi/esi1.htm) | The five-level ESI triage scale used on the ED page. |
| PMC4644024, [door-to-room goals and LWBS](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC4644024/) | Definitions of left-without-being-seen and door-to-provider time. |
| PMC4187098, [clinic no-show study](https://pmc.ncbi.nlm.nih.gov/articles/PMC4187098) | The no-show concept and rate. There is no single standard, so the project states its numerator and denominator. |
| CMS, [hospital-wide readmission fact sheet (NQF 1789)](https://www.cms.gov/priorities/innovation/files/fact-sheet/bpciadvanced-fs-nqf1789.pdf) | The 30-day all-cause unplanned readmission concept. JemHealth's version covers adults 18+ and is not risk-adjusted. |
| AHRQ HCUP, [length of stay definition](https://hcup-us.ahrq.gov/db/vars/siddistnote.jsp?var=los) | Discharge date minus admission date; JemHealth uses a minimum of 1 day. |
| Society of Hospital Medicine, [discharge before noon](https://www.hospitalmedicine.org/pm-23-0004-discharge-before-noon/) | The patient-flow measure. JemHealth shows it as a flow indicator, not a target, and excludes deaths from the denominator. |
| NCQA, [HEDIS Comprehensive Diabetes Care](https://ncqa.org/hedis/measures/comprehensive-diabetes-care) | The diabetes testing, poor control and blood-pressure measures. JemHealth's denominators are simplified. |
| CDC NCHS, [NHAMCS](https://www.cdc.gov/nchs/nhamcs/about/index.html) | National emergency-department statistics used to sanity-check the generator's ED rates. |

## Data engineering

| Source | How it relates to JemHealth |
|---|---|
| Kimball Group, [dimensional modeling techniques](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/type-2/) | Star schema, grain, and the Type 2 slowly changing dimension used for provider history. |
| Kimball Group, [The Subsystems of ETL Revisited](https://www.kimballgroup.com/2007/10/subsystems-of-etl-revisited/) | Quality screens, error-event logging and audit, the ideas behind `dq.issue_log` and the step log. |
| Kimball and Caserta, *The Data Warehouse ETL Toolkit* | Data-quality screens whose results are recorded in an error-event table. |
| SQLServerCentral, [designing SQL Server ETL pipelines](https://www.sqlservercentral.com/articles/designing-sql-server-etl-pipelines-that-dont-break-at-scale) | Landing raw data in staging first so bad values cannot break the warehouse. |
| Microsoft, [incremental load guide](https://technet.microsoft.com/en-us/library/hh393508.aspx) | Staging and reload patterns; JemHealth uses a full rebuild per run instead. |
| IBM, [data quality dimensions](https://www.ibm.com/think/topics/data-quality-dimensions) and UK Government, [data quality dimensions](https://www.gov.uk/government/news/meet-the-data-quality-dimensions) | The dimensions (validity, completeness, uniqueness) that the rule actions map onto. |

## SQL Server, security and recovery

| Source | How it relates to JemHealth |
|---|---|
| Microsoft Learn, [create check constraints](https://learn.microsoft.com/sql/relational-databases/tables/create-check-constraints) | The CHECK constraints that enforce domain rules in `clarity`. |
| Microsoft Learn, [dynamic data masking](https://learn.microsoft.com/en-us/sql/relational-databases/security/dynamic-data-masking) | The `default()` and `partial()` masks on patient identifiers. |
| Microsoft Learn, [row-level security](https://learn.microsoft.com/sql/relational-databases/security/row-level-security) | The security policy and filter predicate that restrict appointments by clinic. |
| Microsoft Learn, [back up and restore SQL Server databases](https://learn.microsoft.com/en-us/sql/relational-databases/backup-restore/back-up-and-restore-of-sql-server-databases) | Full backup with checksum and the SIMPLE recovery-model trade-off. |
| Microsoft Learn, [RESTORE VERIFYONLY](https://learn.microsoft.com/sql/t-sql/statements/restore-statements-verifyonly-transact-sql) | Verification of a backup's readability; the restore drill goes further with `DBCC CHECKDB`. |
| HHS, [HIPAA Security Rule summary](https://www.hhs.gov/guidance/document/summary-hipaa-security-rule) | Context for access-control habits. JemHealth's data is synthetic, so HIPAA does not apply. |

## Power BI and DAX

| Source | How it relates to JemHealth |
|---|---|
| Microsoft Learn, [star schema guidance for Power BI](https://learn.microsoft.com/en-us/power-bi/guidance/star-schema) | The dimension/fact split and the date dimension behind the model. |
| Microsoft Learn, [DAX time intelligence](https://learn.microsoft.com/training/modules/dax-power-bi-time-intelligence/2-functions) | Prior-year comparison concepts; JemHealth compares whole years directly. |
| Microsoft Learn, [Power BI Desktop projects](https://learn.microsoft.com/en-us/power-bi/developer/projects/projects-report) | The report stored as JSON project files. |
| Microsoft Learn, [TMDL overview](https://learn.microsoft.com/en-us/analysis-services/tmdl/tmdl-overview) | The text format of the semantic model. |
| Microsoft Learn, [conditional formatting in tables](https://learn.microsoft.com/en-us/power-bi/create-reports/desktop-conditional-table-formatting) | The colour scales on the Data quality table. |
| Microsoft Learn, [DAX FORMAT](https://learn.microsoft.com/en-us/dax/format-function-dax) | Building the "22 of 22" style display measures. |

## Visualization and dashboard design

| Source | How it relates to JemHealth |
|---|---|
| Stephen Few's dashboard principles, summarised by the [Esri/WHO dashboard guide](https://extranet.who.int/map/help/en/dashboards/11.1/reference/author-effective-dashboards.htm) | One screen for the most important question, visual hierarchy, limited colour, no red/green pairs |

The following are additional supporting references on chart choice, colour and layout. They are noted as further reading rather than sources consulted when the dashboards were first designed:

| Source | Relevant to |
|---|---|
| [Storytelling with Data](https://www.storytellingwithdata.com/blog) | Decluttering, focusing attention, annotation |
| [Datawrapper Academy](https://academy.datawrapper.de/) | Chart-type choice and axis guidance |
| [Financial Times Visual Vocabulary](https://github.com/Financial-Times/chart-doctor/blob/main/visual-vocabulary/README.md) | Choosing a chart form to match the question |
| [Fundamentals of Data Visualization (Claus Wilke)](https://clauswilke.com/dataviz/) | Colour scales, axis baselines, perception |
| [ColorBrewer](https://colorbrewer2.org/) | Colour-blind-safe categorical palettes |
| [Power BI dashboard design tips](https://learn.microsoft.com/en-us/power-bi/create-reports/service-dashboards-design-tips) | Layout and tile arrangement in Power BI |

The project-specific choices (the HbA1c plausible range, the blood-pressure limits, the 90% / 20% / 70% targets, and the three scenario dates) are project assumptions, not sourced values, and are stated as such wherever they appear.
