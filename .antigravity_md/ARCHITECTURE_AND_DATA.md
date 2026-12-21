# Architecture and Data Specification — Ionogram Autoscaling Project

> **Last synced:** 2026-12-21 | **Repo branch / commit:** `testing` (`1cd2033` + pending QC v2.0 commit) | **Root `.m` files:** `70` (`57` on `main`)

## 1. Document Purpose
Technical reference covering the architecture of the automatic vertical and oblique ionogram scaling system, MATLAB R2026b module inventory, data formats, grids, and project conventions.

## 2. Overall Project Structure and Code Branching
The project spans three main tracks:
1. **Vertical CADI sounding (`U-Net + POLAN` + 5-stage pipeline + 6-class quality classifier `C1–C6`)** — primary pipeline for full electron-density profile reconstruction and critical frequency `foF2` estimation for high-latitude stations (primary dataset: Resolute Bay, CHAIN).
2. **Histogram-based `foF2` estimation (Lynn, 2018)** — fast `foF2` estimation from polarization channels (O- and X-modes, with X-mode mapped to equivalent O-mode frequency), retained as an inexpensive cross-check alongside U-Net `foF2`.
3. **Oblique sounding (Blissville, NB – Newton, MA path, $D = 521.95\text{ km}$ / $\approx 520\text{–}530\text{ km}$; Resolute–Eureka planned/future)** — includes:
   - oblique-to-vertical ionogram transformation (2D warping and grid shifting);
   - direct analytical ray tracing for a quasi-parabolic (QP) F2 layer and heuristic vertical profile fitting;
   - interactive manual scaling of oblique ionograms and stratified batch validation.

### Finalized Stage 1 Deliverable Baseline
- **`AutoScaling_PreliminaryReport_final.pdf`** (submitted Dec 15, 2026; 83 pages including trailing blank page; Executive Summary, Sections 1–5, References, and Appendix A starting on p. 69).

### Git Repository, Branching, and Agent Configuration (`AutoScaling_MatLab`)
- The local repository (`N:\AutoScaling_MatLab`) contains **70 root `.m` files** on the active **`testing`** branch (**57** on **`main`**), documented in `README.md` (former `CORRELATION.md` was merged into `README.md`; the legacy `2DELETE/` archive subfolder is excluded from the active MATLAB path).
- Target platform for `AutoScaling_MatLab` is **Windows 11 / MATLAB R2026b** (cross-platform Windows/Linux portability is deferred to a future successor script suite derived from this codebase).
- **`main`** holds settled Stage 1 baselines; **`testing`** holds active Stage 2 extensions, unified annual-stats + correlation diagnostics, QC v2.0, centered-mask U-Net experiments, and oblique QP-ART batch validation modules prior to merging into `main`.
- Shared project knowledge-base Markdown files live in `N:\AutoScaling_MatLab\.antigravity_md\` (migrated from Google Drive Desktop for local Windows I/O stability; root-level duplicates removed in `a4c67d4`), staging/handoff and downloaded data files live in `N:\Antigravity_Data` (and `N:\Antigravity_Download`), and workspace engineering rules live in `GEMINI.md` alongside `.agents/skills/sync-gemini-md/SKILL.md`.

### External Packages and Hardware Environment
- **Compute environment:** MATLAB R2026b (`dlnetwork`, `trainnet`, GPU acceleration) on Windows 11.
- **GPU and memory during U-Net training:** NVIDIA GeForce RTX 3060 (12 GB VRAM); during 1-channel model training on `N:\cadi_synced_out`, VRAM usage was ~6.7 / 12.0 GB (~84% GPU utilization, ~66 °C), and system RAM usage was ~26.8 / 31.9 GB (~84%).
- **PHaRLAP 4.7.4** (`C:\pharlap_4.7.4`, loaded via `startup.m`: `dat`, `src\matlab`, `mex`, with `raytrace_2d.mexw64` and `latlon2raz` verified) — used as an independent physical reference for verification and a foundation for multi-segment `ART_QP.m` and O/X offsets (`gm_freq_offset.m`), whereas the working QP-ART optimization core is implemented in pure vectorized MATLAB without MEX dependencies.

## 3. Key Modules and Scripts

### 3.1. Vertical CADI Pipeline (`U-Net + POLAN`)
- **5-stage pipeline (`cadi_stage1..5_*.m`, `cadi_run_pipeline.m`, `run_cadi_run_pipeline.m`):** raw `.md2`/`.md2.gz` reading $\to$ filtering and tensor construction $\to$ U-Net inference and virtual profile $\to$ POLAN inversion $\to$ Stage 5 (20-panel diagnostics, annual statistics, and sorting into 6 quality categories `C1–C6`). `run_cadi_run_pipeline.m` supports sequential multi-year processing (`yearsToRun`) and multi-model appending via `netID` suffixes (including `_3ch_noisy_only_center`).
- **U-Net training, mask preparation, and evaluation:**
  - `cadi_train_unet.m` / `run_cadi_train_unet.m` / `run_cadi_train_and_evaluate_profile_unet.m` — unified training of 6-channel (`[192, 96, 6]`), 3-channel (`[192, 96, 3]`), and 1-channel (`[192, 96, 1]`) U-Net models (`EncoderDepth = 4`, `Normalization = 'none'`, output `convolution2dLayer(1, 1)` + `sigmoidLayer`, `0.5*Dice + 0.5*BCE` loss, `MiniBatchSize = 32`, `Adam`, piecewise LR `0.001` $\to$ `0.0002`, up to 35 epochs / 91,665 iterations, `ValidationPatience = 8`, `OutputNetwork = 'best-validation-loss'`, `rng(42, 'twister')`, 80% / 10% / 10% split).
  - `process_cadi_pair.m` / `cadi_out_pair2mat.m` / `run_cadi_out_pair2mat.m` — Stage 1 paired filtered (`*.mat`) and raw (`*o.mat`) dataset generation using directional target-mask dilation (`nCell = 2`, `dirCell = -1`).
  - `MakeCenterMaskDataSet.m` — Stage 2 workflow template generating symmetric centered ground-truth masks (`nCell = 2`, `dirCell = 0` in `N:\cadi_synced_out_center`), training `cadi_unet_3ch_noisy_only_center.mat` (`strategy = '3ch_noisy_only'`), and evaluating `'top'`, `'center'`, and `'bottom'` trace edges.
  - `cadi_evaluate_model_profile.m` / `run_cadi_evaluate_model_profile.m` (1ch/3ch/6ch virtual-profile + `foF2` evaluation; defaults `threshold = 0.5`, `min_blob_size = 15`, `edge_choice = 'center'`) and `cadi_evaluate_model.m` / `run_cadi_evaluate_model.m` (3ch/6ch mask + `foF2` evaluation).
  - `extract_fof2_tolerances.m` — reads `*_profile_eval_results.mat` across the 6 Stage 1 U-Net models, computes `foF2` tolerance percentages within $\pm 0.1$, $\pm 0.2$, and $\pm 0.5\text{ MHz}$ alongside `Detection (%)`, `MAE`, `RMSE`, and `Bias`, and writes `fof2_tolerance_summary.csv`.
  - `test_convolution2dLayer.m` — convergence analysis (`trainInfo`, `splitData`) and weight norm analysis (L2, L1, RMS, % share) of `Encoder-Stage-1-Conv-1` across channels and channel groups (Filtered Ch 1–3 vs. Raw Ch 4–6).
- **POLAN true-height inversion:**
  - `polan_fortran_exact.m` — 1-to-1 MATLAB port of POLAN (Titheridge, 1985/1993) with internal subroutines (`sub_polan`, `sub_setup`, `sub_seldat`, `sub_reduce`, `sub_staval`, `sub_coefic`, `sub_adjust`, `sub_peak`, `sub_solve`, `solve_givens_step`, `fn_sumval`, `fn_gind`, `sub_trace`, `sign_fortran`, `init_common_pol`, `unpack_polan_arrays`), explicit `P.Q = Q` sync in `sub_solve`, and an auto-terminator (`[fv_in(end)+0.05, 0.0]` when `ht_in(end) >= 10`).
  - `batch_validate_polan.m` — recursive batch validation of POLAN against `*_pol.mat` reference files (individual `*_pol.png` plots, `log.mat`, and 4x2 `polan_evaluation_metrics.png`).
- **Annual statistics, correlation diagnostics, QC v2.0, and reference comparison:**
  - `cadi_analyze_annual_stats.m` — compiles multi-model annual datasets, computes filtered tensor, virtual-trace (`nPtsV`, unique frequency-bin count `nFreqBinsV`), and POLAN metrics plus `TEC = tecScaleFactor * 0.00124 * SlabT * foF2^2` (TECU), applies configurable **QC v2.0** (`opts.qc`: `minPtsV = 4`, `minFreqBins = 3`, `maxFoF2DiffMHz = 0.5`, optional `minPtsR`), stores `qualityCategory`, `uint16` `qcFlags`, `qcFlagNames`, `qcOpts`, and `qcVersion = 'v2.0'` in `CADI_Summary_<Station>_<Year>_<safeLabel>[<cacheSuffix>].mat` (with read-only cache-safety defaults `opts.cacheSuffix`, `opts.saveSummary`, and `opts.skipPlot`), and exports diurnal and pairwise comparison PNGs (legacy `STEP 5` correlation PNG removed).
  - `cadi_analyze_annual_stats_correlation.m` — per-model `foF2` (U-Net vs. POLAN) correlation and distribution diagnostics from `CADI_Summary_*.mat` with unified `'log'`/`'linear'` frequency axes (`opts.freq_scale_mode`), exporting combined 2-subplot PNGs (1:1 scatter with `2.0–3.0 MHz` zoom inset + Variant B CADI-aligned U-Net log-count histogram) and standalone Variant C 2D `log10(Count)` residual density heatmaps (`opts.plot_varC = true` by default). Dynamically handles any number of entries in `opts.models`.
  - `run_cadi_analyze_annual_stats.m` — unified execution wrapper (replacing standalone `run_cadi_analyze_annual_stats_correlation.m`) configuring all 9 U-Net model variants (including `_3ch_noisy_only_center`), explicit `opts.qc` / `opts.cacheSuffix`, and stage flags (`runAnnualStats`, `runCorrelation`, `corrOpts.freq_scale_mode = 'log'`, `corrOpts.plot_varC = true`) inside a single `diary` log.
  - `cadi_sort_png_by_category.m` / `run_cadi_sort_png_by_category.m` — sorts diagnostic PNGs into 6 category (`YYYY_01`–`YYYY_06`) and/or monthly folders (`moveMode = 1..5`).
  - `cadi_compare_models_annual.m` / `run_cadi_compare_models_annual.m` — annual baseline-vs.-comparison model benchmarking from `CADI_Summary_*.mat` (15-min monthly medians/IQR for C1, $6\times6$ migration tables / $7\times7$ heatmaps, Bias/MAE/RMSE/R).
  - `cadi_analyze_annual_stats_with_david.m` / `run_cadi_analyze_annual_stats_with_david.m` — multi-model annual benchmark against cached `CADI_Summary_<Station>_<Year>_David.mat` (minute-level timestamp alignment; `0.00124` TECU factor).
  - `compare_pipeline_vs_david.m` and `plot_david_annual_stats.m` — full-year 12-panel (3x4) monthly diurnal comparisons/plots against `*_pol.mat` reference files (both verified on `0.00124` TECU scaling).
  - `cadi_compare_with_david.m` / `run_cadi_compare_with_david.m` (file-by-file batch cross-validation of `*_ion.mat` vs. `*_pol.mat`) and `cadi_compare_with_david_mat.m` (single-session interactive POLAN verification against one `*_pol.mat` file).
  - **[Open doc alignment check]** Both `cadi_compare_with_david.m` / `run_cadi_compare_with_david.m` (cited in Preliminary Report Section 3.5.1) and `cadi_compare_with_david_mat.m` (cited in Appendix A) exist in the repo; clarify their distinct batch vs. single-session roles in the Final Report. TEC scaling (`0.00124` TECU) is verified as aligned across all active comparison scripts.

### 3.2. Histogram Method (Lynn, 2018)
- `run_cadi_histogram_fof2_eval.m` — standalone `foF2` evaluation using the O/X-mode histogram method on the 10% test set (5,239 sessions) in read-only mode over paired `192x96x3` tensors and `Y_mask`, exporting `CADI_Histogram_foF2_Examples.png` and `CADI_Histogram_foF2_Summary.png`. Currently uses an internal `fH_map` lookup table (`1.50–1.59 MHz`, default `1.56 MHz`); planned to be coupled directly to `CADI_site_mtrx.m` in the Final Report.

### 3.3. Oblique Sounding
- **Active Blissville–Newton raw archive location:** `E:\!!2026_AutoScaling\Data_Blissville-Boston\Matlab_data_done` (>20,000 files across daily `YYYY-MM-DD` subfolders; replaces legacy `N:\Data_Blissville-Boston\Matlab_data_done` — update legacy default path literals in oblique runner configs when running against the relocated archive).
- `cadi_warp_oblique_matrix.m` and `oblique_to_vertical.m` — 2D inverse matrix remapping (`interp2` onto `192x96`) and 1D oblique-to-equivalent-vertical trace conversion supporting apparent half-path (`R' = P'/2`, `is_half_path = true`) or full group path `P'`.
- `process_oblique_ionograms_methodA.m` / `run_process_oblique_ionograms_methodA.m` and `run_methodA_batch_blissville_newton.m` — Method A ("Warp-First, Trace-Second") batch pipeline and resumable 20,000+ file high-throughput runner using `cadi_unet_1ch_mixed.mat` + `polan_fortran_exact.m`.
- `select_oblique_candidates_for_manual_scaling.m` — two-stage read-only candidate indexer (`candidates_index.{mat,csv}`) and 12-stratum (`4 Seasons x 3 UT slots`) copy-out selector (`selected_manifest.{mat,csv}`) for manual scaling and QP-ART verification.
- `cadi_interactive_oblique_scaler.m` — interactive 4-panel GUI for manual oblique trace/mask scaling on the equivalent vertical grid with full oblique-mapped trace/POLAN persistence (`*_ion.mat`) and optional `*_ion.png` export.
- `qp_art_oblique.m` (tested in `test_qp_art_oblique.m` vs. PHaRLAP `ART_croft.m`) — vectorized analytical ray tracing for a spherical single-layer QP F2 layer (Croft & Hoogasian, 1968), elevation homing over 450 angles (`0.5°–89.5°`), 18-step range bisection ($<10^{-4}\text{ km}$), and 14-step `MOF_F2` bisection ($<0.002\text{ MHz}$).
- `fit_qp_profile_to_oblique.m` (tested in `test_fit_qp_synthetic.m`) — direct Nelder–Mead (`fminsearch`, up to 250 iter / 600 evals, subsampled to 25 pts) fitting of `(foF2, hmF2, ymF2)` to lower-ray `(f_ob, R')` with soft bounds, skip-zone penalties, and optional `MOF_obs` locking. Formal parameter uncertainty estimation is planned for the Final Report.
- `run_qp_synthetic_validation.m` — 3-regime synthetic forward/inverse validation (`free` vs. `mof`) on Blissville–Newton (`D = 521.95 km`, `R_E = 6371.2 km`, `is_half_path = true`).
- `run_qp_batch_manual_blissville.m` (Step 5A) and `make_step5b_qp_figures.m` (Step 5B) — batch Direct QP-ART evaluation across ~131 `raw\` and stratified `raw_bad\` manually scaled Blissville–Newton sessions (`qp_manual_batch_results.{mat,csv}`) plus headless overview and 10-case regime spot-check PNG figure generation.
- `demo_oblique_qp_vs_polan.m` — single-session 1x2 comparison of Direct QP-ART rays/profiles against `Method A + POLAN`.

## 4. Data Formats, Grids, and Conventions
- **CADI grid:** `f_grid` (`1x96`, `double`, MHz; 89 discrete CADI frequency bins in histogram diagnostics), `h_grid` (`192x1`, `double`, km, 3 km step from 0 to 573 km).
- **Tensors and datasets:** `X_tensor` (`192x96x3`, `single`, dB normalized to `[0, 1]`), `X_tensor_6ch` (`192x96x6`, `single`), `X_tensor_filt` (`192x96x3`, `single`), `X_tensor_orig` (`192x96x3`, `single`), `Y_mask` (`192x96`, `logical`), `david_pts_virtual`, `david_pts_real`, `Peak_foF2`, `Peak_hmF2`.
- **Result and log files:** `*_ion.mat` (supports multi-model `netID`-suffixed fields such as `*_3ch_noisy_only` and `*_3ch_noisy_only_center`), `CADI_Summary_<Station>_<Year>_<safeLabel>[<cacheSuffix>].mat` (QC v2.0 adds `nFreqBinsV`, `qcFlags`, `qcFlagNames`, `qcOpts`, `qcVersion`), `N:\cadi_proc\cadi_pipeline_RB.log`.
- **Excluded suffixes/prefixes during directory scans:** `_ion.mat`, `_pol.mat`, `cadi_unet_`.
- **Units and constants:** frequencies in MHz; heights, ranges, and group paths in km; angles in degrees; electron density in $\text{cm}^{-3}$ ($N_e = 1.24 \times 10^4 f_p^2$); Earth radius $R_E = 6371.2\text{ km}$; on oblique Blissville–Newton ionograms, apparent half-range $R' = P'/2$ (`is_half_path = true`) is used.
- **Metadata limitation:** `unetOpts` does not directly store the input tensor name (`X_tensor_filt` vs. `X_tensor_orig`), so older/side runs are verified against output values/dimensions on matching timestamps `DT`.