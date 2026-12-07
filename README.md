# AutoScaling_MatLab

**README.md**                               This file with description of scripts and functions

**CADI_data_format.txt**                    Description of CADI ionogram format


## ADDITIONAL SCRIPTS

**CADI_site_mtrx.m**                        Returns a structure containing station-specific configuration parameters for CADI ionosonde sites, including geographic coordinates, geophysical constants, antenna polarities, spacings, azimuths, and phase corrections. 

**CustomColormap.m**                        Create custom colormap for polarization ionograms

**sync_cadi_data.m**                        Script to synchronize and extract matching .pol and .md2.gz files Includes hierarchical scanning, dual logging, and a final summary table

**parse_polan_file_synced.m**               Parses text-based POLAN output files (.pol), extracts session headers, input virtual heights, peak characteristics (foF2, hmF2), real heights, and calculation coefficients, and saves the structured data into a .mat file.

**run_parse_polan_synced.m**                Batch processes all .pol files in the given directory tree Extracts data to .mat. If plot_flag == 1, also generates and saves PNG plots

**run_pol.m**                               run run_parse_polan_synced() function


## READING & PROCESSING CADI RAW DATA (md2)

**CADI_data_iono_reader_mtrx.m**            Function [CADI Data Reader] for extraction of all ionograms existed in md2 file as a structure and in addition prepare matrices for selected ionograms contained in in md2 file and save extracted data as *_ion.mat file

**CADI_process_iono_mtrx.m**                Script that use CADI_data_iono_reader_mtrx() for reading and plotting ionograms using CADI data (*.md2 file) extracting all ionograms existed in md2 file as a structure and in addition prepare matrices for selected ionograms contained in in md2 file

**CADI_process_iono_mtrx_station_year.m**   Script that use CADI_data_iono_reader_mtrx() for reading and plotting one year of ionograms using CADI data (*.md2 file) extracting all ionograms existed in md2 files  as a structure and in addition prepare matrices for selected ionograms contained in in md2 file

**remove_cadi_interference.m**              Removes vertical noise lines from CADI ionograms. The input M_raw must be the original numerical matrix in dB (no NaNs).

**remove_cadi_interference_v2.m**           Removes solid and dashed vertical noise lines V2 (default function for ionogram filtering)


## PROCESSING CADI DATA TOGETHER WITH DAVID'S PROFILES from *.pol FILES

**CADI_remove_ion_mat_pol_station_year.m**  Scans a directory to synchronize and clean up data archives by identifying and deleting orphaned/asynchronous .pol and minute .mat files that lack corresponding pairs, ensuring archive integrity.

**update_pol_records_from_text.m**          Scans PolPath for *.pol files, extracts ScaleHt and SlabT, finds paired *_pol.mat files, updates records. Peak to include foF2, hmF2, ScaleHt, SlabT, and saves them back. Failures are logged to pol_update_fail.log in the root of PolPath.

**Plot_CADI_ion_im2PNG.m**                  Batch processes CADI ionosphere data files (*_ion.mat) and files with scaled and real-height (POLAN) ionospheric profiles (*.pol) provided by David and converted to (*_pol.mat), applies multi-antenna interference filtering and phase analysis, saves processed matrices back to files, and exports comprehensive 20-panel diagnostic ionogram plots with profiles as high-resolution PNG images.


**cadi_visualize_from_mat.m**               Performs rapid batch visualization of unified CADI ionogram dataset `.mat` files across a complete directory tree. 
* Performance Optimization: Pre-initializes graphics handles (figures, axes, and surface objects) once prior to execution, significantly accelerating rendering speed across large datasets.
* Flexible Source Selection: Automatically scans folders, filters out raw files (`_ion.mat`, `_pol.mat`), and allows switching between filtered datasets and original noisy recordings (`*o.mat`) via a logical flag.
* Professional Layout: Renders a 3-panel professional figure featuring an amplitude power ionogram (with custom colormap), separated O-mode (blue) and X-mode (red) traces, and a mask contour combined with David's reference profile.
* Automated Export: Automatically extracts session dates and times from filenames or metadata, updates plot titles dynamically, and exports high-resolution `.png` figures directly alongside source `.mat` files.

**run_cadi_visualize_from_mat.m**          A lightweight execution wrapper script configured to launch the batch visualization pipeline (`cadi_visualize_from_mat.m`) with predefined target directories and visualization parameters (such as targeting original noisy recordings).

**cadi_visualize_from_mat_single.m**       Provides an interactive, single-file visualization tool for detailed manual inspection of individual CADI dataset samples.
* Interactive Selection: Prompts the user via a graphical file dialog (`uigetfile`) to select any unified CADI sample `.mat` file.
* Advanced Visual Styling: Employs a non-linear logarithmic frequency axis with customized tick marks, full bounding boxes, and enlarged typography tailored for presentations and technical reports.
* High-Contrast Mode Blending: Converts multi-channel tensor data into vivid high-contrast RGB composites, mapping true O-modes to deep blue shades and X-modes to deep red shades on a clean white background.

## POLAN MATLAB CODE PORTED FROM FORTRAN & COMPARE DAVID'S REAL HEIGHT PROFILE WITH MATLAB POLAN CALCULATION

**polan_fortran_exact.m**                   Exact 1-to-1 line-by-line MATLAB translation of Titheridge's Fortran-77 POLAN source files: polan.f, polsin.f, polsub.f, and polmis.f.

**batch_validate_polan.m**                  Performs batch processing, validation, and comparative analysis of MATLAB POLAN inversion results against reference dataset files (`*_pol.mat`).
* Recursive Search & Organization: Recursively scans `InPath` for all `*_pol.mat` files and replicates the folder hierarchy in `OutPath`.
* Batch Processing & MATLAB POLAN Execution: Extracts virtual ionospheric heights and reference parameters from each file, runs `polan_fortran_exact.m`, and computes key parameters (`foF2`, `hmF2`, `ScaleHt`, and `SlabT`).
* Comparative Visualization: Uses a single reusable figure window to render and export individual verification plots (`*_pol.png`) for every session, featuring virtual input traces, reference real heights, MATLAB inversion profiles, and an embedded parameter summary box.
* Consolidated Logging: Compiles all valid inversion structures (`res_all`, `rec_all`) into a single `log.mat` file in the root of `OutPath`.
* Statistical Evaluation & Metrics: Computes `MAE` and `RMSE` across all four parameters and exports a 4x2 evaluation figure (`polan_evaluation_metrics.png`) with error distribution histograms and equal-axis 1:1 regression scatter plots.

**cadi_compare_with_david_mat.m**           Single-session verification tool for the MATLAB POLAN port (`polan_fortran_exact.m`) against David's reference manual scaling (`*_pol.mat`).
* Data Loading & Inversion: Reads virtual heights $h'(f)$, reference real heights, peak parameters (`foF2`, `hmF2`), and geomagnetic/session settings (`FH`, `Dip`, `Start`, `Amode`) from a single `*_pol.mat` file, then runs `polan_fortran_exact()`.
* Console & Visual Comparison: Prints a `foF2`/`hmF2` difference report to the Command Window and opens a figure overlaying the input virtual trace, David's reference real-height profile, and the MATLAB POLAN real-height profile with a summary annotation box.

## PREPARE DATA FOR TRAINING, TRAINING, EVALUATING, VISUALIZING

**process_cadi_pair.m**                     Loads a pair of CADI _ion.mat and _pol.mat files, resamples/pads them to a standardized 3-channel tensor (192x96x3) and binary logical mask (192x96), extracts virtual/real profiles and F2 peak parameters from POLAN records.

**cadi_out_pair2mat.m**                     Batch processes CADI ionogram and polarization files, saving all required tensors, masks, grids, real profiles and peaks into unified .mat files required for net training purposes. This function uses process_cadi_pair() function.

**run_cadi_out_pair2mat.m**                 Run cadi_out_pair2mat() twice to batch-convert paired *_ion.mat and *_pol.mat files into standardized 192x96x3 training tensors (filtered and original noisy) as well as prepare and save all variables required for cadi_train_unet(). 

**cadi_train_unet.m**                       Trains a U-Net deep learning model in MATLAB R2026b using trainnet for ionogram O-mode trace segmentation.

**run_cadi_train_unet.m**                   run cadi_train_unet() function

**cadi_evaluate_model.m**                   Evaluates the trained U-Net model on the held-out 10% test split (use trained *.mat file)

**run_cadi_evaluate_model.m**               run cadi_evaluate_model() function

**cadi_evaluate_model_profile.m**           Evaluates the trained U-Net model on the held-out test split, extracts predicted virtual ionospheric profiles from masks (top, center, or bottom edge), compares them against David's reference virtual profiles (david_pts_virtual), and computes height error metrics (use trained *.mat file).

**run_cadi_evaluate_model_profile.m**       run cadi_evaluate_model_profile() function

**run_cadi_train_and_evaluate_profile_unet.m** Combined execution wrapper script that sequentially trains a U-Net model using `cadi_train_unet.m` (for a specified input strategy) and immediately evaluates its virtual profile extraction accuracy via `cadi_evaluate_model_profile.m` (`threshold = 0.5`, `min_blob_size = 15`, `edge_choice = 'center'`).

**test_convolution2dLayer.m**               Diagnostic analysis script that inspects training convergence and first-layer channel weight distributions across all 6 trained U-Net models (`6ch_combined`, `3ch_noisy_only`, `3ch_mixed`, `3ch_filtered`, `1ch_noisy_only`, `1ch_mixed`).
* Training & Split Summary: Loads `trainedNet`, `trainInfo`, and `splitData` from each model `.mat` file, printing dataset split counts, stopping reason, total epochs/iterations, final training loss, and best/final validation loss.
* First Conv2D Channel Weight Analysis: Extracts weights from the first `Convolution2DLayer` (`Encoder-Stage-1-Conv-1`), computes per-channel `L2`, `L1`, and `RMS` norms along with relative percentage shares (`L2%`, `L1%`), and reports aggregated `Filtered (Ch 1–3)` vs. `Raw (Ch 4–6)` weight contributions for the 6-channel model.

## AUTOMATED 5-STAGE CADI PROCESSING PIPELINE (U-NET + POLAN)

**cadi_stage1_md2_to_mat.m**                  Stage 1 of the CADI pipeline: Scans, unzips (.gz to .md2 without deleting), filters by datetime range, and extracts raw ionogram matrices into *_ion.mat files using CADI_data_iono_reader_mtrx.

**cadi_stage2_filter_and_tensors.m**          Stage 2 of the CADI pipeline: Scans minute *_ion.mat files within the specified datetime range, applies multi-antenna interference filtering, constructs the 17-layer ion_dat matrix, generates standardized U-Net input tensors, and appends them to the files.

**cadi_stage3_unet_virtual_profile.m**       Stage 3 of the CADI pipeline: Loads the trained U-Net model, runs batched inference on *_ion.mat files, extracts virtual height profile ScaleV_unet and foF2_unet, and appends results.

**cadi_stage4_polan_inversion.m**            Stage 4 of the CADI pipeline: Loads the U-Net extracted virtual height profile ScaleV_unet, runs Titheridge's POLAN real-height inversion, and appends ScaleR_polan and polanRes.

**cadi_stage5_plot_20panel.m**               Stage 5 of the CADI pipeline: Generates and exports comprehensive 20-panel diagnostic ionogram plots with overlaid thin black lines for U-Net virtual profiles and POLAN real-height profiles as PNGs.

**cadi_stage5_plot.m**                       Stage 5 (Variant 2) of the CADI pipeline: Generates and exports to PNG 20-panel diagnostic ionogram plots including cropped U-Net 6-channel tensor visualizations in the 5th column and NE/SW polarization histograms in Row 4 (Cols 1-2).

**cadi_run_pipeline.m**                      Master wrapper script to execute all stages of the CADI processing, inversion, and visualization pipeline sequentially with English console and file logging in the root of outBaseDir.

**run_cadi_run_pipeline.m**                  MASTER EXECUTION SCRIPT FOR CADI PROCESSING PIPELINE  This script sets up the paths, station parameters, time windows, and executes the complete 5-stage CADI pipeline using cadi_run_pipeline

## CADI ANNUAL STATISTICS, U-NET VALIDATION & QUALITY SORTING PIPELINE

**cadi_analyze_annual_stats.m**            Scans all processed `*_ion.mat` files for a full year, compiles an annual summary dataset, computes pipeline coverage statistics and automatic 6-category quality classification, and exports monthly diurnal variation plots and comparative analysis figures  
* Annual Summary Compilation: Scans minute session files, extracts profile parameters, TEC, and U-Net metrics, saving a consolidated `CADI_Summary_*.mat`  
* Pipeline Coverage & Statistics: Computes processing success rates, identifying drops between virtual and real profile inversions  
* Automatic Quality Classification: Categorizes sessions into 6 distinct classes (Good F2 profiles, E/Es misidentifications, jagged profiles, blanketing Es, weak ionosphere/blackout, and missed F-region traces)  
* Diurnal & Comparative Visualization: Generates 12-panel monthly diurnal plots for foF2, foF2_unet, hmF2, TEC, Scale Height, and Slab Thickness, alongside a direct POLAN vs U-Net foF2 comparison  

**run_cadi_analyze_annual_stats.m**         Execution wrapper script that sets up base directories, station codes, and target years, initializes automated `diary` logging, and executes the annual statistics pipeline.  

**cadi_sort_png_by_category.m**             Sorts and moves generated session PNG plots into category-specific subdirectories (categories 1 to 6 mapped to `YYYY_01` through `YYYY_06` folders) based on the automatic quality classification results.

**run_cadi_sort_png_by_category.m**         Execution wrapper script for `cadi_sort_png_by_category.m` with `opts.moveMode` configuration and automated `diary` logging. Automatically loads the existing `CADI_Summary_<Station>_<Year>.mat` (or runs `cadi_analyze_annual_stats.m` if missing) before sorting PNG plots into category folders.

**cadi_compare_models_annual.m**            Multi-model annual comparison tool that benchmarks one base U-Net model against one or more compared models using consolidated `CADI_Summary_*.mat` files (`summaryData` structures) with automated `diary` logging (`Comparison_<Station>_<Year>.log`).
* Timestamp Synchronization: Loads all specified summary `.mat` files, computes the exact intersection of session timestamps across models, and filters all vector fields to common sessions.
* Group Diurnal Variations: Computes 15-minute binned monthly medians and interquartile ranges (IQR, 25th–75th percentiles) for Category 1 profiles across `foF2`, `hmF2`, `TEC`, and `SlabT`, exporting combined 12-panel (3x4) figures (`Group_Diurnal_<Param>_<Station>_<Year>.png`).
* Quality Category Migration: Generates 6x6 category confusion matrices (C1–C6) between the base and each compared model, printing migration tables to the log and exporting 7x7 heatmaps (with totals) as `Heatmap_Cat_<Base>_vs_<Comp>.png`.
* Pairwise Physical Statistics & Plots: On sessions classified as Category 1 by both models, computes `Bias`, `MAE`, `RMSE`, and Pearson `R` for `foF2`, `hmF2`, `TEC`, and `SlabT`, exporting 2x2 regression scatter plots (`Scatter_*.png`), 2x2 error distribution histograms (`ErrorHist_*.png`), and 12-panel pairwise diurnal scatter/median figures (`Diurnal_*.png`).

**run_cadi_compare_models_annual.m**        Execution wrapper script that configures the cell array of annual summary `.mat` file paths, model labels (e.g., `{'6-CH', '1-CH'}`), target station/year, and output directory, then launches `cadi_compare_models_annual.m`.

## COMPARE CADI ANNUAL STATISTICS OBTAINED USING U-NET TRAINED NETWORK & DAVID MANUAL SCALING DATA

**plot_david_annual_stats.m**                 Scans David's manual scaling *_pol.mat files, extracts Peak parameters (foF2, hmF2, SlabT, and calculated TEC), and exports 4 multi-panel figures showing monthly diurnal variations with individual points, mean curves, and median curves.

**compare_pipeline_vs_david.m**             Compares annual automated pipeline results (U-Net + POLAN) against David's manual scaling reference archive (`*_pol.mat`) across a full year.
* Data Loading & Filtering: Loads `CADI_Summary_<Station>_<Year>.mat` (or triggers `cadi_analyze_annual_stats.m` if missing/rebuilding), filters pipeline sessions to Category 1 (Good F2 profiles), and extracts `foF2`, `hmF2`, `SlabT`, and calculated `TEC` from all reference `*_pol.mat` files.
* Diurnal Visualization & Export: Computes 15-minute binned, 3-point smoothed monthly median curves and exports four 12-panel (3x4) PNG comparison figures (`foF2`, `hmF2`, `SlabT`, `TEC`) overlaying pipeline and reference scatter points and medians.

**cadi_analyze_annual_stats_with_david.m**  Multi-model annual benchmark tool that compares pre-compiled neural network summary datasets (`CADI_Summary_*.mat`) directly against David's manual scaling reference archive (`*_pol.mat`).
* Reference Caching & Synchronization: Scans `davidDir` to build or load a cached `CADI_Summary_<Station>_<Year>_David.mat` (extracting `foF2`, `hmF2`, `SlabT`, and scaled bottomside `TEC`) and synchronizes timestamps to the minute across each configured NN model.
* Classification & Error Diagnostics: Exports a 6-category classification bar chart (`David_vs_<Model>_CategoryBar.png`) showing how each NN classified David's reference ionograms, plus 2x2 error histograms (`David_vs_<Model>_ErrorHist.png`) and equal-axis 2x2 regression scatter plots (`David_vs_<Model>_Scatter.png`) for Category 1 matches.
* Hybrid Monthly Diurnal Plots: Generates 12-panel (3x4) diurnal figures (`David_vs_<Model>_Diurnal_<Param>.png`) overlaying 15-minute binned NN Category 1 medians and IQR shading (blue) against David's raw scatter points and 1-hour binned medians/IQR (red).

**run_cadi_analyze_annual_stats_with_david.m** Execution wrapper script that configures directory paths, station/year, cache rebuild and TEC scaling options, and the list of 8 U-Net model variants, enables `diary` logging (`CADI_David_Stats_<Station>_<Year>.log`), and runs `cadi_analyze_annual_stats_with_david.m`.

**cadi_compare_with_david.m**               Performs direct file-by-file cross-validation of automated pipeline outputs (`*_ion.mat`) against David's manual scaling dataset (`*_pol.mat`) matched by identical base filenames.
* Extraction & Success Rate: Safely extracts reference peak parameters (`foF2`, `hmF2`, `ScaleHt`, `SlabT`) and pipeline POLAN outputs (`polanRes`, `ScaleR_polan`), reporting overall and matched inversion success percentages.
* Statistical Metrics & Scatter Panel: Computes `Bias`, `MAE`, `RMSE`, and Pearson `R` for all four parameters, prints a summary table to the console, and exports a 2x2 regression scatter plot (`CADI_Validation_Regression_vs_David.png`) with ideal 1:1 and linear fit lines.

**run_cadi_compare_with_david.m**           Execution wrapper script that sets input/output directory paths, initializes `diary` logging to `CADI_Validation_Log.txt`, and executes `cadi_compare_with_david.m` inside a `try/catch` block.

## HISTOGRAM-BASED foF2-ONLY AUTOSCALING (BASED ON LYNN, 2018)

**run_cadi_histogram_fof2_eval.m**           Self-contained implementation, threshold calibration, and benchmark evaluation of the Lynn (2018) histogram-based `foF2`-only autoscaling method on the independent 10% CADI test split (5,239 sessions) in read-only mode.
* Dual-Input & Polarization Processing: Loads paired filtered (`*.mat`) and raw (`*o.mat`) 3-channel CADI tensors (`192x96x3`: Amplitude, O-mode, X-mode) alongside reference `Y_mask` ground truth from `splitData`.
* Height Gating & Exact Magnetoionic Shift: Integrates F-region frequency histograms strictly within `180–550 km` (excluding E/Es layers below `130 km`) and maps X-mode histograms onto the O-mode frequency axis via the exact magnetoionic relation $f_x = 0.5\left(f_H + \sqrt{f_H^2 + 4 f_o^2}\right)$ using station-specific electron gyrofrequencies ($f_H \approx 1.50\text{–}1.59\text{ MHz}$).
* Multi-Mode & Threshold Sweep Evaluation: Tests four histogram modes (`O+X Combined`, `O-only`, `X-only shifted`, `Amp-only shifted`) across a 7-step relative threshold sweep (`0.10` to `0.40`, `min_abs_power = 0.30`) combined with two sequential Lynn (2018) decision filters (4-neighbor mean check and 7-point moving median) to suppress noise spikes without shifting the critical frequency edge.
* Metrics & Diagnostic Export: Prints a full comparison table (`Detection Rate`, `MAE`, `RMSE`, `Bias`, `R`) to the Command Window and exports two PNG figures: a 6-panel diagnostic gallery (`CADI_Histogram_foF2_Examples.png`, rendered on the logarithmic frequency grid via `pcolor`) and a summary error/scatter plot (`CADI_Histogram_foF2_Summary.png`) for direct comparison against U-Net.

## OBLIQUE-TO-VERTICAL IONOGRAM TRANSFORMATION

**cadi_warp_oblique_matrix.m**              Transforms a 2D oblique ionogram intensity matrix (in dB) into an equivalent vertical ionogram matrix at the path midpoint using inverse coordinate mapping (Breit-Tuve and Martyn's equivalence theorems).
* Geometry & Curvature Models: Supports both spherical Earth (`'spherical'`, default, $R_E = 6371.2\text{ km}$ with modified secant-law curvature correction `k_corr = 1.08`) and flat Earth (`'flat'`) backward mapping for any great-circle Tx–Rx ground distance `D_km`.
* Flexible Path Axis Handling: Accommodates oblique ionograms indexed either by half-path / apparent range $R' = P'/2$ (`is_half_path = true`, default) or by total group path $P'$ (`is_half_path = false`).
* Grid Resampling & Masking: Projects the oblique matrix onto a target equivalent vertical grid (`f_vert_grid`, `h_vert_grid`, e.g., the standard `192x96` CADI U-Net grid) via 2D linear interpolation (`interp2`), filling out-of-bounds and non-physical beyond-horizon regions ($k \cdot \sin\phi_0 \ge 0.995$) with the minimum noise floor, and returns the warped matrix along with lookup maps (`f_ob_map`, `p_ob_map`).

**oblique_to_vertical.m**                   Converts a 1D oblique ionogram trace `(f_ob, P')` into an equivalent vertical ionogram trace `(f_vert, h'_vert)` and reflection-layer incidence angles (`phi0_deg`) using Breit-Tuve and Martyn's equivalence theorems.
* Geometry & Curvature Models: Implements both spherical Earth with the modified secant law (`'spherical'`, default `k_corr = 1.08` for 500–700 km paths such as Blissville–Newton or Resolute–Eureka) and flat Earth (`'flat'`, `k_corr = 1.0`) approximations.
* Trace Filtering & Lower-Ray Selection: Removes `NaN` entries and non-physical points where group path $P' \le D + 2.0\text{ km}$, truncates the trace at the maximum oblique frequency (MUF nose) to retain the lower-ray branch, and outputs the equivalent vertical trace sorted in ascending frequency order.

**process_oblique_ionograms_methodA.m**     Batch processing pipeline for oblique ionograms using Method A ("Warp-First, Trace-Second"): warps raw oblique matrices onto the standard `192x96` CADI equivalent vertical grid, applies vertical-grid broadening (`pool_params`), normalization (`[0, 1]`), and optional upper-height cutoff (`h_max_km`) to suppress 2F reflections, runs 1-channel U-Net inference (`cadi_unet_1ch_mixed.mat`), extracts 1D vertical/oblique traces, performs POLAN true-height inversion (`polan_fortran_exact.m`), saves `*_ion.mat` outputs, and optionally exports 2x2 diagnostic PNGs.

**run_process_oblique_ionograms_methodA.m** Execution wrapper script for `process_oblique_ionograms_methodA.m` with path configuration, POLAN/geometry parameters (Blissville–Newton, `D = 520 km`), height cutoff (`h_max_km = 450 km`), and automated timestamped `diary` logging.

**run_methodA_batch_blissville_newton.m**   Resumable high-throughput Method A batch runner for the full Blissville–Newton raw archive (`N:\Data_Blissville-Boston\Matlab_data_not_done`, ~15,800 files across daily `YYYY-MM-DD` subfolders).
* Directory Mirroring & Resume: Strictly excludes the nested output root (`done`) and non-raw `.mat` files (`*_ion.mat`, `*_pol.mat`, `cadi_unet_*`), mirrors daily folders into `done\<YYYY-MM-DD>\`, skips already-completed `*_ion.mat` / `*_ion.png` pairs on resume, and isolates per-file errors into a dedicated error log alongside a timestamped `diary` log.
* Throughput & Headless Rendering: Auto-resolves `cadi_unet_1ch_mixed.mat`, precomputes constant `192x96` spherical warp maps once (exact match to `cadi_warp_oblique_matrix.m`), adapts dynamically to variable raw `(freq, hght)` grids, and reuses a single invisible figure (`Visible='off'`) with periodic reset (`fig_reset_every = 500`) to avoid UI focus stealing during 15,000+ PNG exports.

**cadi_interactive_oblique_scaler.m**       Interactive 4-panel MATLAB GUI for manual scaling and ground-truth mask annotation of oblique ionograms on the equivalent vertical CADI grid (for U-Net transfer learning / fine-tuning).
* Interactive Annotation: Supports peak-snapping point placement (LMB), undo (RMB), multi-segment trace gaps (`Space`), scroll-wheel mask thickness control, POLAN inversion preview (`Enter`), empty/bad-ionogram finalization, and bidirectional file navigation (`Left`/`Right` arrows).
* Tensor Validation & Persistence: Displays the broadened `[0, 1]` input tensor, masked tensor validation view, native oblique ionogram, and raw equivalent vertical ionogram; supports Smart Resume (starts at the first unannotated file) and saves `X_tensor_1ch`, `unet_mask`, `img_vert_raw`, manual clicks, and POLAN profiles into `*_ion.mat`.

**select_oblique_candidates_for_manual_scaling.m** Two-stage stratified candidate indexing, selection, and read-only copy-out utility for manual scaling and `Direct QP-ART` verification across both Blissville–Newton archive layouts (`done_legacy` and `not_done_new`).
* Stage 1 Indexing (`candidates_index.mat` / `.csv`): Scans both sources without modifying source archives, deduplicates sessions by timestamp, verifies complete triplets (`*.mat`, `*_ion.mat`, `*_ion.png`), computes F-region signal metrics (background, noise sigma, peak SNR, active columns, frequency span, contiguous runs/gaps, ridge smoothness) from raw `pwr`/`freq`/`hght`, and reads only common `*_ion.mat` fields (`real_profile`, `unet_mask`, `unet_prob`, `ut_timestamp`).
* Stage 2 Stratified Selection & Copy-Out (`selected_manifest.mat` / `.csv`): Stratifies into 12 categories (`4 Seasons × 3 configurable UT slots`), filters out clear blackouts/empty noise, selects up to `N_target` (default `20`, configurable `15–25`) day-diverse sessions per category mixing clean/extended traces with a configurable share (`featured_frac = 0.20`) of featured/challenging valid-echo cases, and copies triplets into `<output_root>\<Season>_<UT_slot>\{raw,ion,png}\` alongside an empty `manual\` folder.

## DIRECT OBLIQUE RAY TRACING & QUASI-PARABOLIC (QP) F2 PROFILE FITTING

**qp_art_oblique.m**                        Vectorized Analytical Ray Tracing (ART) for a single spherically-symmetric Quasi-Parabolic (QP) F2 layer (Croft & Hoogasian, 1968) with fast elevation homing to a target ground range `D_km` (no MEX or extra toolbox dependencies).
* Path Geometry & Grids: Defaults to the Blissville, NB – Newton, MA link (`D_km = 521.95` km, $R_E = 6371.2\text{ km}$, `is_half_path = true` for apparent half-path $R' = P'/2$; `false` for total group path $P'$). Evaluates a user-provided `f_vec` or an auto-generated 180-point grid (`max(1.0, 0.25*foF2)` to `3.5*foF2` MHz) over a 450-angle coarse elevation fan (`0.5°–89.5°`).
* Ray Homing & Nose Refinement: Refines ground-range crossings via 18-step bisection (`|gnd - D_km| < 1e-4` km) to separate lower and upper (Pedersen) rays, refines `MOF_F2` via 14-step bisection (`< 0.002` MHz, expanding the upper bracket up to 12× by `1.15` if needed), and extracts minimum lower-ray delay (`delay_F2`, `f_delay_F2`) alongside the 150-point vertical profile (`h_prof`, `fp_prof`, `Ne_prof`).
* Physical Guards: Returns an empty/NaN result struct for non-physical inputs (`foF2 <= 0`, `ymF2 <= 0`, or base height `hmF2 - ymF2 <= 50` km) and filters grazing or non-reflecting elevation angles (`cos_gamma < 1`, positive discriminant, `A > 0`, `C > 0`).

**fit_qp_profile_to_oblique.m**             Heuristic direct oblique-domain inversion of a single-layer spherical QP F2 profile (`foF2`, `hmF2`, `ymF2`) from lower-ray oblique trace points `(f_obs, p_obs)` using `qp_art_oblique.m` and base-MATLAB Nelder–Mead optimization (`fminsearch`).
* Trace Preprocessing & Initialization: Filters `NaN`/invalid points (`f_obs > 0.5` MHz, `p_obs > 0`, requiring `>= 4` points), sorts by ascending frequency, subsamples traces exceeding 25 points down to 25 evenly indexed points for speed, and computes an automatic initial guess `p0` via spherical Breit–Tuve / modified Martyn equivalence (`k = 1.08`, `ymF2_0 = 80.0` km) when `p0` is omitted.
* Bounds, Cost Function & Constraints: Enforces `lb = [1.5, 180.0, 30.0]`, `ub = [18.0, 450.0, 130.0]`, and layer base height `hmF2 - ymF2 >= 100.0` km via soft quadratic barriers (`MaxIter = 250`, `MaxFunEvals = 600`, `TolX = TolFun = 1e-3`). Minimizes lower-ray MSE combined with skip-zone penalties for missed frequencies (`400 * n_miss + 2000 * max(0, f_miss_max - MOF)^2`) and an optional explicit `MOF_obs` matching penalty (`1500 * (MOF_sim - MOF_obs)^2`) to break lower-ray degeneracy.
* Post-Fit Synthesis & Metrics: Synthesizes a 160-point dense oblique trace (`art_fit`), evaluates residuals (`rmse_km`, `mae_km`, `n_matched`/`n_total`) on all input points via `'pchip'` interpolation, and returns fitted parameters, `p0`, solver convergence metadata (`iterations`, `funcCount`, `exitflag`), and per-iteration `history` (`iter`, `funcCount`, `cost`, `params`).

**demo_oblique_qp_vs_polan.m**              End-to-end diagnostic script that applies direct oblique QP-ART profile fitting (`fit_qp_profile_to_oblique.m`) to a raw (`*.mat`) or processed (`*_ion.mat`) oblique ionogram and compares the recovered F2 profile against `Method A + POLAN`.
* Input & 1F Trace Extraction: Standardizes raw/cleaned power matrices, frequency/height vectors, `is_half_path`, and UT timestamps (prompting via file dialog if `mat_path` is empty). Extracts the 1F lower ray either from the power matrix via the built-in `extract_1f_ridge` helper (`r_win_km = [280, 440]` km, `f_min_F2 = 2.5` MHz, peak `>= 8.0` dB and `>= 6.0` dB above window median, 5-point moving-median outlier gate `<= 18.0` km, longest contiguous segment with gaps `<= 0.8` MHz) or from `S.scaled_oblique` (`use_auto_ridge = false`).
* `MOF_obs` Modes & Diagnostics: Resolves `MOF_obs` (`'auto'` default locks to `max(f_ob) + 0.12` MHz when `extract_1f_ridge` detects an O-to-X mode drop `diff(R') < -4.5` km at index `>= 4`, otherwise leaves unconstrained; numeric scalar locks explicitly; `[]`/`NaN` leaves unconstrained), prints a QP-ART vs. POLAN summary table, renders a 1x2 diagnostic figure, and optionally exports a 300-dpi `*_qp_vs_polan.png` (`save_png = true`).

**test_qp_art_oblique.m**                   Standalone validation and timing benchmark script for `qp_art_oblique.m` on the Blissville–Newton path (`D_km = 521.95` km, $R_E = 6371.2\text{ km}$, `foF2 = 5.5` MHz, `hmF2 = 280.0` km, `ymF2 = 85.0` km, `1.5–10.0` MHz at `0.05` MHz step).
* PHaRLAP Cross-Check & Visualization: Reports synthesis runtime, `MOF_F2`, `delay_F2`, and ray counts; automatically cross-checks lower-ray ground-range and group-path errors against PHaRLAP's `ART_croft.m` when available on the MATLAB path; and plots a 1x2 figure of the synthetic oblique trace and vertical QP profile.

**test_fit_qp_synthetic.m**                 Standalone synthetic self-consistency test for `fit_qp_profile_to_oblique.m` on the Blissville–Newton path (`D_km = 521.95` km, `is_half_path = true`).
* Noisy Trace Recovery: Generates a 22-point synthetic lower-ray trace (`2.0–6.50` MHz) from a known QP F2 layer (`foF2 = 5.50` MHz, `hmF2 = 280.0` km, `ymF2 = 85.0` km) with reproducible Gaussian noise (`rng(42)`, $\sigma = 1.5\text{ km}$), runs unconstrained fitting with automatic initial guess, prints parameter errors and trace RMSE/MAE, and plots a 1x2 oblique-fit and vertical-profile comparison.

**run_qp_synthetic_validation.m**           Multi-case synthetic forward ray-tracing and inverse QP-ART profile-fitting validation runner for the Blissville–Newton path (`D_km = 521.95` km, $R_E = 6371.2\text{ km}$, `is_half_path = true`).
* Multi-Regime Verification: Evaluates three distinct single-layer QP F2 profiles (moderate `[6.0, 280, 80]`, low `foF2`/high `hmF2` `[4.5, 330, 90]`, and high `foF2`/thin layer `[8.5, 240, 55]`) under both unconstrained (`MOF_obs = []`) and MOF-constrained (`MOF_obs = MOF_true`) fitting, printing a summary table of parameter recovery errors, `RMSE_R'`, iteration/function-evaluation counts, and monotonic cost reduction, with optional 3x2 diagnostic plotting (`do_plot = true`).