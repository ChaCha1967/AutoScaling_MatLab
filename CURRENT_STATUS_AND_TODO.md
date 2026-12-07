### 3. `CURRENT_STATUS_AND_TODO.md`

# Current Status and TODO (Deadline: December 15, 2026 — Preliminary Report)

## 1. Component Readiness Status

### Implemented and Verified
- **Vertical CADI pipeline (5 stages) and U-Net models:** trained 6 models (`6ch_combined`, `3ch_noisy_only`, `3ch_mixed`, `3ch_filtered`, `1ch_noisy_only`, `1ch_mixed`). On the held-out test set (5,239 RB sessions), `6ch_combined` achieved 99.94% trace detection and `foF2 MAE = 0.134 MHz` (`Mean Dice = 0.7309`, `Height MAE = 11.03 km`, `RMSE = 18.42 km`), while `1ch_mixed` on 10,478 sessions achieved `Mean Dice = 0.6473`, `Height MAE = 13.92 km`, `RMSE = 77.82 km`, 98.26% detection, and `foF2 MAE = 0.200 MHz`.
- **Annual RB 2009 run and reference profile validation:** completed an annual run of ~104.4–105k RB 2009 ionograms across 8 variants with sorting into 6 categories and comparison against reference profiles (12,067 profiles for 2009).
- **Histogram method (Lynn, 2018):** implemented and tested (`run_cadi_histogram_fof2_eval.m`) on the test set (5,239 sessions) for `foF2` comparison against U-Net.
- **Repository `AutoScaling_MatLab` and `testing` branch:** 54 `.m` files aligned with `README.md`; oblique sounding work isolated on the `testing` branch.
- **QP-ART and profile-fitting prototypes (`Blissville–Newton`):** implemented and tested `qp_art_oblique.m` (checked against PHaRLAP `ART_croft.m`: range error $\le 0.000100\text{ km}$, group path error $5.14 \times 10^{-10}\text{ km}$, runtime ~100 ms), `fit_qp_profile_to_oblique.m` (on synthetic data with $\sigma = 1.5\text{ km}$ in 0.99 s: $\Delta f_oF_2 = +0.005\text{ MHz}$, $\Delta h_mF_2 = -0.17\text{ km}$, $\Delta y_mF_2 = -0.58\text{ km}$, `RMSE = 1.26 km`), and `demo_oblique_qp_vs_polan.m` (evening case `20201125_223100` and morning case `20201125_123100` tested).
- **Report and presentation drafts:** prepared Preliminary Report outline (Deliverable 1.1, due **December 15, 2026**), locked Section 3 subsections (`3.X`, `3.Y`, `3.Z`, `3.W`, with `3.V` ready to lock), and assembled a presentation draft (`U-Net_Power_Point_v01_2.pdf`, 37 slides) `[subsection numbering in the current report text requires verification]`.

### In Progress / Incomplete
- Final assembly, proofreading, and English translation of the Preliminary Report (Sections 1–4 and Conclusion) by **December 15, 2026**.
- Reference comparison on Blissville–Newton oblique ionograms using manual scaling (4–6 representative sessions via `cadi_interactive_oblique_scaler.m`) and committing new QP-ART modules to the repository/`README.md`.

### Milestone Scope Split: Preliminary Report (Dec 15, 2026) vs. Final Report (Mar 15, 2027)
- **Preliminary Report (Dec 15, 2026 — Tasks 3.1a–b, 3.2a–c, 3.3a–c):** Focus on completing the vertical CADI pipeline and Lynn (2018) histogram `foF2` evaluation, validating `Direct QP-ART` (`qp_art_oblique.m`, `fit_qp_profile_to_oblique.m`) on representative Blissville–Newton oblique ionograms (without requiring `Direct QP-ART` vs. `Equiv. Vertical + POLAN` comparison for Dec 15), and drafting Sections 1–4 and Conclusions.
- **Deferred to Final Report (Mar 15, 2027 — Tasks 3.1c–d, 3.2d, 3.3d):**
  - Reprocessing the 2008–2013 ionogram archive using `raw` inputs (`3ch_noisy_only`).
  - Further `POLAN` calibration and tuning.
  - Porting and validating oblique ionogram ray-tracing and fitting algorithms on Resolute–Eureka polar link data once available.

## 2. Priority TODO List
1. **[Critical by Dec 15, 2026]** Select 4–6 representative Blissville–Newton sessions (evening/night with clean F2 and Pedersen ray, morning/day with E layer and O/X splitting, and 2F if available), perform manual scaling of 1F O-mode and `MOF_F2` in `cadi_interactive_oblique_scaler.m`, and run a fair comparison of `Direct QP-ART` vs. `(Equiv. Vertical + POLAN)` for Section 4.
2. **[Critical by Dec 15, 2026]** Consolidate and complete drafts of Sections 1–4 and Conclusion of the Preliminary Report, verify numbers/equations/references, and prepare the final English text.
3. **[Medium priority]** Commit new oblique-sounding scripts to the repository (`testing` / `README.md`) and update `ARCHITECTURE_AND_DATA.md` / `PHYSICS_NOTES.md` based on test results.
5. **[Deferred to Stage 2 / Final Report — March 15, 2027]** Bulk reprocessing of the 2008–2013 dataset (~600k RB sessions) on raw/noisy-only streams (including checking the 3-channel model on unfiltered data `[requires verification]`), detailed analysis of POLAN metrics (`hmF2`, `SlabT`, `TEC`), automated 1F trace extraction on oblique ionograms, and processing Resolute–Eureka data once available.

## 3. Risks and Open Questions
- **Hard December 15, 2026 deadline:** avoid over-investing in deep re-engineering of the single-layer QP model for daytime E-layer conditions; document single-layer QP-ART behavior and limitations in Section 4.
- **Resolute–Eureka data:** data for the Resolute–Eureka path are not yet available at this stage.

### Steps 5–6 Execution Focus (Blissville–Newton Direct QP-ART for Dec 15, 2026 Report)
- **Manual Scaling & Dataset Status (~196 sessions):** Completed manual 1F O-mode trace scaling in effective vertical coordinates, oblique profile export, and PNG review across ~196 sessions (~131 conditionally good in `raw`; ~65 poorer/challenging in `raw_bad`), with no standalone `MOF_obs` field in `*_ion.mat`.
- **Step 5 (Batch `Direct QP-ART` Run):** Run `fit_qp_profile_to_oblique.m` and `qp_art_oblique.m` on the manually scaled oblique traces from `raw` (~131) and a targeted subset of `raw_bad` (~20–30), recording `foF2`, `hmF2`, `ymF2`, `RMSE_R'`, `exitflag`, iteration/function counts, and lower-bound `ymF2 = 30.0 km` hits, with optional spot checks against manual-trace `POLAN` profiles on 2–4 illustrative cases.
- **Step 6 (Examples & Section 4 Draft):** Select 6–8 representative examples (successful `raw` fits, lower-ionosphere/E-layer `ymF2` compression cases, and `raw_bad` incomplete/noisy traces), prepare overlay/profile figures, and pass the consolidated summary to the Section 4 report chat without expanding into season/UT geophysical statistics (deferred to the Mar 15, 2027 Final Report).