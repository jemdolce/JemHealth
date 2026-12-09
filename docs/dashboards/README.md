# Dashboards

Five report pages answer the questions a hospital operations or quality team actually asks, plus a Checks page that verifies them. Every page reuses the same layout grid, fonts and spacing, so the report reads as one product.

| Page | The question | Final screenshot |
|---|---|---|
| [Patient access](patient-access.md) | Can patients get appointments, and do they show up? | ![Patient access](../screenshots/dashboards/patient-access.png) |
| [ED operations](ed-operations.md) | How quickly are ED patients seen, and when is it busiest? | ![ED operations](../screenshots/dashboards/ed-operations.png) |
| [Inpatient quality](inpatient-quality.md) | Do patients come back within 30 days, and how efficiently are they discharged? | ![Inpatient quality](../screenshots/dashboards/inpatient-quality.png) |
| [Population health](population-health.md) | Is chronic disease well managed against targets? | ![Population health](../screenshots/dashboards/population-health.png) |
| [Data quality](data-quality.md) | Can we trust the numbers? | ![Data quality](../screenshots/dashboards/data-quality.png) |

The **Checks page** is not a sixth clinical dashboard. It recomputes the 27 core measures against SQL and sits beside the report so a wrong number can be traced to the stage where it first went wrong.

The measures are defined in [../metric-definitions.md](../metric-definitions.md), the visual choices and colour reasoning in [../design-decisions.md](../design-decisions.md), and the numbers behind each page in [../results-and-limits.md](../results-and-limits.md).
