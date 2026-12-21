# Current Status and TODO (Stage 2 — Final Report Deadline: March 15, 2027)

> **Last synced:** 2026-12-21 | **Repo branch / commit:** `testing` (`1cd2033` + pending QC v2.0 commit) | **Root `.m` files:** `70` (`57` on `main`)

## 1. Stage 1 Completion Status (Submitted December 15, 2026)
- **Deliverable 1.1 submitted:** `AutoScaling_PreliminaryReport_final.pdf` (83 pages, including Appendix A from p. 69), plus clean and tracked DOCX/PDF handoff packages.
- **Jay's Preliminary Report comments addressed:**
  - `18.0 MHz` `foF2` upper-bound ceiling explained in Section 4.3.2 (planned to be tightened for Stage 2).
  - Parameter uncertainty roadmap added to Section 4.3.2 (`fit_qp_profile_to_oblique.m`).
  - Multi-regime synthetic validation (`run_qp_synthetic_validation.m`) added to Section 4.3.2.
  - **Fig. 3.5** updated with log-frequency scatter points (`2.0–3.0 MHz` zoom inset), Variant B log-count histograms across 89 CADI frequency bins, and expanded caption (`cadi_analyze_annual_stats_correlation.m`).
  - `C1–C6` assignment logic clarified in Section 3.4.1 and Appendix A (`cadi_analyze_annual_stats.m`); `f_H` notation standardized to ground level ($h = 0\text{ km}$); `run_methodA_batch_blissville_newton.m` file count reconciled to `>20,000`.
- **Stage 1 validated baselines:**
  - **Vertical U-Net + POLAN:** 6 trained models (`3ch_noisy_only` selected as operational model: `foF2 MAE = 0.140 MHz`, `99.92%` detection vs. `6ch_combined`: `0.134 MHz`, `99.94%`). Full-year RB 2009 run (104,448 ionograms) classified ~75% as valid F-layer profiles; vs. 12,067 reference profiles, `foF2 MAE ≈ 0.15 MHz` with uniform offsets in `hmF2` (~`+25 km`), `SlabT` (~`+44 km`), and `TEC` (~`+0.9 TECU`).
  - **Lynn (2018) histogram:** `0.27–0.29 MHz` MAE (90–91% detection) on filtered data; retained as an inexpensive cross-check.
  - **Blissville–Newton oblique QP-ART:** converged on 124/131 good-quality manually scaled sessions (median vs. POLAN within bounds: `+0.19 MHz` in `foF2`, `-12.6 km` in `hmF2`).

## 2. Recent Stage 2 Repository & Workflow Updates (Dec 17–21, 2026)
- **Centered target-mask U-Net experiment (`35cfb38`, `a4c67d4`):** added `MakeCenterMaskDataSet.m` (`dirCell = 0` symmetric mask, `cadi_unet_3ch_noisy_only_center.mat`) and wired `_3ch_noisy_only_center` + sequential multi-year processing (`yearsToRun`) into `run_cadi_run_pipeline.m`.
- **Unified annual stats + correlation runner (Dec 20, 2026):** removed obsolete `STEP 5` correlation PNG from `cadi_analyze_annual_stats.m`, deleted redundant `run_cadi_analyze_annual_stats_correlation.m` and `CORRELATION.md` (merged into `README.md`), and unified all 9 U-Net models (including `_3ch_noisy_only_center`) under `run_cadi_analyze_annual_stats.m` (`RB 2008`, `freq_scale_mode = 'log'`, `plot_varC = true`).
- **QC v2.0 `C1–C6` tightening & verification (Dec 21, 2026):** added configurable `opts.qc` (`minPtsV = 4`, `minFreqBins = 3`, `maxFoF2DiffMHz = 0.5`, optional `minPtsR`), `nFreqBinsV`, `uint16` `qcFlags`, `qcVersion = 'v2.0'`, and read-only cache-safety (`opts.cacheSuffix`, `opts.saveSummary`, `opts.skipPlot`) to `cadi_analyze_annual_stats.m`. Verified on RB 2008 ($N = 104{,}806$: `423` / `385` / `151` `C1 -> C3` migrations for `6ch-combined` / `3ch-noisy-only` / `3ch-noisy-only-center`), RB 2009 David refs ($12{,}067$: `0.00%–0.05%` recall change, `foF2` MAE improved), and RB 2008 David refs ($4{,}657$: `0–1` drops).
- **Blissville–Newton archive relocation:** active raw oblique dataset path is now `E:\!!2026_AutoScaling\Data_Blissville-Boston\Matlab_data_done` (replacing legacy `N:\Data_Blissville-Boston\Matlab_data_done`).
- **Single-Source-of-Truth, local storage & Windows 11 scope (`a4c67d4`, `31d25c3`, `1cd2033`):** consolidated the 4 shared `.md` knowledge-base files in `N:\AutoScaling_MatLab\.antigravity_md\` and staging/download/handoff data in `N:\Antigravity_Data` (replacing unstable Google Drive Desktop virtual-drive paths); updated `GEMINI.md` (confirming Windows 11 / MATLAB R2026b target for `AutoScaling_MatLab`, with cross-platform Windows/Linux portability deferred to a future successor suite) and `.agents/skills/sync-gemini-md/SKILL.md`.

## 3. Known PDF & Formatting Defects to Fix for Final Report Polish
- **Garbled symbols/units:**
  - p. 31 (Section 3.4.3, item 1): `ATΕΣ ΜΑΕ = 0.22 TECU` $\to$ `ΔTEC MAE = 0.22 TECU`.
  - p. 48 (Section 3.6.2, item 2): `Bias = +0.001 MF / MAE = 0.286 Λ MHz` (fix broken formula rendering).
  - p. 50 (Fig. 3.13 caption): `f852 Error` $\to$ `foF2 Error`.
  - p. 59 (Section 4.3.2, synthetic validation Case 2): remove stray `N` in `|ΔfoF2| ≈ 0.066–0.067 N MHz` and add missing commas/separators.
- **Table column wrapping/alignment:** repair headers and shifted cells in **Tables 3.2** (p. 21), **3.6** (p. 31), and **3.8** (pp. 41–42).
- **Script name consistency:** clarify in Final Report prose that both `cadi_compare_with_david.m` / `run_cadi_compare_with_david.m` (batch file-by-file comparison, Section 3.5.1, p. 40) and `cadi_compare_with_david_mat.m` (single-session POLAN check, Appendix A, pp. 71, 77) exist in the repo with distinct roles.
- **Executive Summary phrasing:** keep Lynn (2018) wording measured (avoid stating it "failed on unfiltered data").

## 4. Final Report (March 15, 2027) Backlog — Tasks 3.1c–d, 3.2d, 3.3d
1. **Presentation deck & post-submission notes:** review `AutoScaling_Presentation_PowerPoint_Comments.pdf` and finalize presentation deck.
2. **Independent / leave-one-year-out validation:** run targeted cross-year / temporally independent checks without rewriting the pipeline core.
3. **Run-to-run variability:** quantify U-Net variability across a practical set of repeated training runs.
4. **POLAN offset diagnosis & calibration (`hmF2`, `SlabT`, `TEC`):** evaluate `_3ch_noisy_only_center` (`dirCell = 0`) vs. Stage 1 (`dirCell = -1`), test reference virtual-height traces in `polan_fortran_exact.m` (`batch_validate_polan.m`), harmonize `start_val`/valley/topside settings, and frame as diagnosis/calibration rather than a guaranteed zero-offset proof.
5. **Six-category QC (`C1–C6`) audit:** QC v2.0 (`nPtsV < 4`, `nFreqBinsV < 3`, `|foF2_unet - foF2| > 0.50 MHz`) implemented and verified on RB 2008/2009; remaining items: document precision on unreferenced sessions and evaluate deferred along-`ScaleV` tensor/mask coherence and multi-criteria confidence score proposals (tracked as TODOs in `cadi_analyze_annual_stats.m`).
6. **Code hygiene & alignment:** TEC scaling (`0.00124` TECU) is now verified as aligned between `compare_pipeline_vs_david.m` and `cadi_analyze_annual_stats.m`; remaining items: couple `run_cadi_histogram_fof2_eval.m` directly to `CADI_site_mtrx.m`, update legacy `N:\Data_Blissville-Boston\...` default paths in oblique wrappers to `E:\!!2026_AutoScaling\Data_Blissville-Boston\...`, and clean up the legacy `2DELETE/` archive folder.
7. **Oblique QP-ART Final Stage:** perform PHaRLAP `ART_croft.m` cross-checks, run MOF-constrained oblique fitting, tighten the `18.0 MHz` `foF2` upper bound, add parameter uncertainty estimates to `fit_qp_profile_to_oblique.m`, and port/validate on **Resolute–Eureka** data once available.
8. **2008–2013 raw reprocessing:** bulk reprocess RB archive (~600k sessions) using `3ch_noisy_only` (and/or `_3ch_noisy_only_center` comparisons via `yearsToRun`) on raw inputs.