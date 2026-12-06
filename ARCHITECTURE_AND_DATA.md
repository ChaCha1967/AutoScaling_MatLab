###`o	ARCHITECTURE_AND_DATA.md`

# Architecture and Data Specification — Ionogram Autoscaling Project

## 1. Document Purpose
Technical reference covering the architecture of the automatic vertical and oblique ionogram scaling system, MATLAB R2026b module inventory, data formats, grids, and project conventions.

## 2. Overall Project Structure and Code Branching
The project spans three main tracks:
1. **Vertical CADI sounding (`U-Net + POLAN` + 5-stage pipeline + 6-class quality classifier `C1–C6`)** — primary pipeline for full electron-density profile reconstruction and critical frequency `foF2` estimation for high-latitude stations (primary dataset: Resolute Bay, CHAIN).
2. **Histogram-based `foF2` estimation (Lynn, 2018)** — fast `foF2` estimation from polarization channels (O- and X-modes, with X-mode mapped to equivalent O-mode frequency), robust under ionogram degradation in challenging high-latitude conditions.
3. **Oblique sounding (Blissville, NB – Newton, MA path, $D \approx 520\text{–}530\text{ km}$; Resolute–Eureka planned/future)** — includes:
   - oblique-to-vertical ionogram transformation (2D warping and grid shifting);
   - direct analytical ray tracing for a quasi-parabolic (QP) F2 layer and heuristic vertical profile fitting;
   - interactive manual scaling of oblique ionograms for ground-truth validation.

### Git Repository and Branching (`AutoScaling_MatLab`)
- The local repository contains 54 `.m` files synchronized with `README.md` (following the script-description audit and update).
- The **`main`** branch holds stable/validated implementations (vertical pipeline + U-Net models + POLAN + histogram method).
- The **`testing`** branch is used for experimental and new oblique sounding modules (including ray-tracing prototypes, QP profile fitting, and the interactive scaler) prior to finalization and merging into `main`.

### External Packages and Hardware Environment
- **Compute environment:** MATLAB R2026b (`dlnetwork`, `trainnet`, GPU acceleration).
- **GPU and memory during U-Net training:** NVIDIA GeForce RTX 3060 (12 GB VRAM); during 1-channel model training on `N:\cadi_synced_out`, VRAM usage was ~6.7 / 12.0 GB (~84% GPU utilization, ~66 °C), and system RAM usage was ~26.8 / 31.9 GB (~84%).
- **PHaRLAP 4.7.4** (`C:\pharlap_4.7.4`, loaded via `startup.m`: `dat`, `src\matlab`, `mex`, with `raytrace_2d.mexw64` and `latlon2raz` verified) — used as an independent physical reference for verification and a foundation for multi-segment `ART_QP.m` and O/X offsets (`gm_freq_offset.m`), whereas the working QP-ART optimization core is implemented in pure vectorized MATLAB without MEX dependencies.

## 3. Key Modules and Scripts

### 3.1. Vertical CADI Pipeline (`U-Net + POLAN`)
- **5-stage pipeline:** raw `.md2` reading $\to$ filtering and tensor construction $\to$ U-Net inference and virtual profile $\to$ POLAN inversion $\to$ Stage 5 (20-panel diagnostics, annual statistics, and sorting into 6 quality categories `C1–C6`).
- **U-Net training and evaluation:**
  - `cadi_train_unet.m` / `run_cadi_train_unet.m` / `run_cadi_train_and_evaluate_profile_unet.m` — training and evaluation of 6-channel (`[192, 96, 6]`) and 3-channel (`[192, 96, 3]`) U-Net models on paired filtered (`*.mat`) and unfiltered/noisy (`*o.mat`) data.
  - `cadi_train_unet_1ch.m` / `run_cadi_train_unet_1ch.m` — training a 1-channel U-Net (`EncoderDepth = 4`, input `[192, 96, 1]`, `Normalization = 'none'`, output `convolution2dLayer(1, 1)` + `sigmoidLayer`, `fileDatastore` with `read_single_1ch`, `MiniBatchSize = 32`, `Adam`, `Piecewise` LR from `0.001` to `0.0002`, 35 epochs / 91,665 iterations, `ValidationPatience = 8`, `OutputNetwork = 'best-validation-loss'`, `rng(42, 'twister')`, 80% train / 10% val / 10% test split).
  - `cadi_evaluate_model_profile_1ch.m` / `run_cadi_evaluate_model_profile_1ch.m` and `cadi_evaluate_model_profile.m` / `run_cadi_evaluate_model_profile.m` — evaluation on the held-out test set (default `threshold = 0.5`, `min_blob_size = 15`, `edge_choice = 'center'`).
  - `test_convolution2dLayer.m` — convergence analysis (`trainInfo`, `splitData`) and weight norm analysis (L2, L1, RMS, % share) of the first convolutional layer (`Encoder-Stage-1-Conv-1`) across channels and channel groups (Filtered Ch 1–3 vs. Raw Ch 4–6).
- **POLAN true-height inversion:**
  - `polan_fortran_exact.m` — port of the POLAN algorithm (Titheridge, 1985/1993) with internal routines (`sub_polan`, `sub_setup`, `sub_seldat`, `sub_reduce`, `sub_staval`, `sub_coefic`, `sub_adjust`, `sub_peak`, `sub_solve`, `solve_givens_step`, `fn_sumval`, `fn_gind`, `sub_trace`, `sign_fortran`, `init_common_pol`, `unpack_polan_arrays`). Includes explicit saving of `P.Q = Q` in `sub_solve` and an auto-terminator at the start of `polan_fortran_exact` (`[fv_in(end)+0.05, 0.0]` when `ht_in(end) >= 10`).
  - `batch_validate_polan.m` — batch validation of POLAN.
- **Annual statistics, quality categories, and reference comparison:**
  - `run_cadi_sort_png_by_category.m` — sorting plots/results into 6 categories with logging (`CADI_Sort_<Station>_<Year>_Mode<N>.log`) and assembly of `CADI_Summary_<Station>_<Year>.mat`.
  - `cadi_compare_models_annual.m` / `run_cadi_compare_models_annual.m` — annual comparison of a baseline model against other models from `CADI_Summary_*.mat` (15-minute monthly medians and IQR for Category 1, $6\times6$ migration matrices / $7\times7$ heatmaps, Bias/MAE/RMSE/R).
  - `cadi_analyze_annual_stats_with_david.m` / `run_cadi_analyze_annual_stats_with_david.m` — batch comparison of up to 8 U-Net variants with reference cache `CADI_Summary_<Station>_<Year>_David.mat` (minute-level alignment via `dateshift`).
  - `cadi_compare_with_david.m` / `run_cadi_compare_with_david.m` / `cadi_compare_with_david_mat.m` / `compare_pipeline_vs_david.m` — file-level validation of `*_ion.mat` against reference `*_pol.mat` (`records.Peak: foF2, hmF2, ScaleHt, SlabT`) exporting `CADI_Validation_Regression_vs_David.png` and `CADI_Validation_Log.txt`.

### 3.2. Histogram Method (Lynn, 2018)
- `run_cadi_histogram_fof2_eval.m` — standalone `foF2` evaluation using the O/X-mode histogram method on the test set (5,239 sessions) in read-only mode over paired `192x96x3` tensors and `Y_mask`, exporting `CADI_Histogram_foF2_Examples.png` and `CADI_Histogram_foF2_Summary.png`.

### 3.3. Oblique Sounding
- `cadi_warp_oblique_matrix.m` — 2D inverse remapping of an oblique ionogram matrix (dB) onto a target vertical grid (e.g., `192x96`) via `interp2`, supporting half-path (`R' = P'/2`, `is_half_path = true`) or full path `P'`.
- `oblique_to_vertical.m` — 1D conversion of an oblique trace `(f_ob, P')` to equivalent vertical `(f_vert, h'_vert)` and incidence angles `phi0_deg`.
- `plot_oblique_comparison_2x2.m` and `plot_oblique_shifted_cadi_2x2.m` — 2x2 diagnostic scripts comparing filtering (`filter_params = [noise_percentile, noise_margin_db]`), pooling (`pool_params = [win_h_bins, win_f_bins, alpha_blend]`), and grid shifting (`shift_params = [dH_km, C_f]`).
- `cadi_interactive_oblique_scaler.m` — interactive manual scaling tool for oblique ionograms (variable-width mask, finalization via POLAN or `NaN`, saving to `*_ion.mat`).
- `qp_art_oblique.m` — vectorized analytical ray tracing for a spherical single-layer QP F2 layer following Croft & Hoogasian (1968), range homing to `D` over 450 elevation angles (`0.5°–89.5°`), root refinement by bisection (18 iterations, $<10^{-4}\text{ km}$), and `MOF_F2` bisection (14 iterations, $<0.002\text{ MHz}$); tested in `test_qp_art_oblique.m` against PHaRLAP `ART_croft.m`.
- `fit_qp_profile_to_oblique.m` — heuristic fitting of `(foF2, hmF2, ymF2)` directly to lower-ray points `(f_ob, R')` via Nelder–Mead (`fminsearch`, up to 250 iterations / 600 function evaluations, no extra toolboxes, decimation to 25 points when `N > 25`, initial guess `p0` via equivalent vertical projection); tested in `test_fit_qp_synthetic.m`.
- `demo_oblique_qp_vs_polan.m` — 1x2 visualization of an oblique ionogram with overlaid QP-ART rays and comparison of vertical `fp(h)` profiles from QP-ART and `Method A + POLAN`, including a temporary `extract_1f_ridge` helper.

## 4. Data Formats, Grids, and Conventions
- **CADI grid:** `f_grid` (`1x96`, `double`, MHz), `h_grid` (`192x1`, `double`, km, 3 km step from 0 to 573 km).
- **Tensors and datasets:** `X_tensor` (`192x96x3`, `single`, dB values normalized to `[0, 1]`), `X_tensor_6ch` (`192x96x6`, `single`), `X_tensor_filt` (`192x96x3`, `single`), `X_tensor_orig` (`192x96x3`, `single`), `Y_mask` (`192x96`, `logical`), `david_pts_virtual`, `david_pts_real`, `Peak_foF2`, `Peak_hmF2`.
- **Result and log files:** `*_ion.mat` (in directories such as `N:\cadi_proc\RB\2013\`, containing `DT`, `f_grid`, `h_grid`, `H_orig`, `W_orig`, `GainNoise`, `ion_dat`, `ionolQ`, `headerStruct`, `siteStruct`, plus `mask_pred...`, `ScaleV_unet...`, `ScaleR_polan...`, `foF2_unet...`, `unetOpts...`, `polanOpts...`, `polanRes...` with variant suffixes or oblique test fields `freq_mhz`, `hght`, `pwr_cleaned`, `scaled_oblique`, `real_profile`, `eff_vertical`, `config`, `ut_timestamp`), `CADI_Summary_<Station>_<Year>.mat`, `N:\cadi_proc\cadi_pipeline_RB.log`.
- **Excluded suffixes/prefixes during directory scans:** `_ion.mat`, `_pol.mat`, `cadi_unet_`.
- **Units and constants:** frequencies in MHz; heights, ranges, and group paths in km; angles in degrees; electron density in $\text{cm}^{-3}$ ($N_e = 1.24 \times 10^4 f_p^2$); Earth radius $R_E = 6371.2\text{ km}$; on oblique Blissville–Newton ionograms, apparent half-range $R' = P'/2$ (`is_half_path = true`) is used.
- **Metadata limitation:** `unetOpts` does not directly store the input tensor name (`X_tensor_filt` vs. `X_tensor_orig`), so when auditing older or side runs, input streams are checked against output values/dimensions (`foF2_unet`, `ScaleR_polan`) on matching timestamps `DT`.