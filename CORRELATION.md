# CORRELATION.md — Correlation Analysis Scripts

Documentation for standalone correlation-analysis scripts and wrappers in `N:\AutoScaling_MatLab`. All future updates and new scripts for `foF2` (U-Net vs. POLAN) correlation analysis are tracked here rather than in `README.md`.

## STANDALONE CORRELATION PLOTTING (U-NET vs. POLAN)

**cadi_analyze_annual_stats_correlation.m** Standalone per-model correlation plotting function (`corrStats = cadi_analyze_annual_stats_correlation(outBaseDir, sStation, targetYear, opts)`) loading cached `CADI_Summary_<Station>_<Year>_<Label>.mat` files and exporting individual enlarged `foF2` (U-Net) vs. `foF2` (POLAN) figures in both `.png` (200 DPI) and `.fig` formats into `Correlation_<Station>_<Year>\`.
* Variant 1 Baseline Styling: Draws a thin gray `1:1 Ideal` reference line (`[0.65, 0.65, 0.65]`, `0.8 pt`) first (underneath), plots solid opaque red data points (`[0.85, 0.08, 0.08]`, `MarkerFaceAlpha = 1.0`, `Size = 14`) on top, omits the linear regression `Fit` line and inset zoom, and sets `CreateFcn` so saved `.fig` files open visibly when double-clicked.
* Metrics & Return Value: Filters to `opts.allowedCats` (default Category 1, Good F2 Only), computes `N`, Pearson `R`, `RMSE`, `MAE`, and `Bias` (`mean(foF2_POLAN - foF2_U-Net)`), prints a console summary table, and returns the `corrStats` struct array.

**run_cadi_analyze_annual_stats_correlation.m** Execution wrapper script configuring the 8 U-Net model variants (`6ch-combined`, `3ch-noisy-only`, `3ch-mixed-raw`, `3ch-mixed`, `3ch-filtered`, `1ch-noisy-only`, `1ch-mixed-raw`, `1ch-mixed`) for `'RB'` (`2009`, `N:/cadi_proc/`) and visual styling options, then invoking `cadi_analyze_annual_stats_correlation`.
