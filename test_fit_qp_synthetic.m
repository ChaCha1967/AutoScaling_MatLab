% TEST_FIT_QP_SYNTHETIC Self-consistency test for fit_qp_profile_to_oblique.m
% Generates a noisy synthetic oblique trace for Blissville-Newton (D = 521.95 km)
% and verifies recovery of true (foF2, hmF2, ymF2).

clear; clc; close all;

D_km         = 521.95;
is_half_path = true;

% True QP F2 parameters
true_p = [5.50, 280.0, 85.0]; % [foF2, hmF2, ymF2]

% 1. Generate synthetic lower-ray trace + realistic Gaussian noise (sigma = 1.5 km)
f_true_grid = linspace(2.0, 6.50, 22);
art_true = qp_art_oblique(true_p(1), true_p(2), true_p(3), D_km, f_true_grid, is_half_path);

rng(42);
f_obs = art_true.f_low;
p_obs = art_true.p_low + 1.5 * randn(size(art_true.p_low));

% 2. Run heuristic oblique fitting (auto initial guess, no MOF_obs given)
fit_res = fit_qp_profile_to_oblique(f_obs, p_obs, D_km, is_half_path);

% 3. Print comparison
fprintf('=== Module 2 Synthetic Recovery Test (D = %.2f km) ===\n', D_km);
fprintf('Optimization time : %.2f s (%d iterations)\n', fit_res.elapsed_sec, fit_res.iterations);
fprintf('Initial guess p0  : foF2 = %.2f MHz, hmF2 = %.1f km, ymF2 = %.1f km\n', fit_res.p0);
fprintf('True parameters   : foF2 = %.2f MHz, hmF2 = %.1f km, ymF2 = %.1f km\n', true_p);
fprintf('Fitted parameters : foF2 = %.2f MHz, hmF2 = %.1f km, ymF2 = %.1f km\n', ...
    fit_res.foF2, fit_res.hmF2, fit_res.ymF2);
fprintf('Parameter errors  : dfoF2 = %+.3f MHz, dhmF2 = %+.2f km, dymF2 = %+.2f km\n', ...
    fit_res.foF2 - true_p(1), fit_res.hmF2 - true_p(2), fit_res.ymF2 - true_p(3));
fprintf('Trace fit RMSE    : %.2f km (MAE = %.2f km, matched %d/%d pts)\n', ...
    fit_res.rmse_km, fit_res.mae_km, fit_res.n_matched, fit_res.n_total);

% 4. Diagnostic plot
figure('Name', 'Module 2: Synthetic QP Fitting Test', 'Color', 'w', 'Position', [150, 150, 1150, 460]);
tiledlayout(1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');

nexttile; hold on; grid on; box on;
plot(f_obs, p_obs, 'ko', 'MarkerFaceColor', 'y', 'MarkerSize', 6, 'DisplayName', 'Noisy observed trace');
plot(fit_res.art_fit.f_low, fit_res.art_fit.p_low, 'b-', 'LineWidth', 2.2, 'DisplayName', 'Fitted lower ray');
plot(fit_res.art_fit.f_high, fit_res.art_fit.p_high, 'r--', 'LineWidth', 1.6, 'DisplayName', 'Fitted upper ray');
xlabel('Oblique Frequency f_{ob}, MHz', 'FontWeight', 'bold');
ylabel('Apparent Half-Path R'' = P''/2, km', 'FontWeight', 'bold');
title(sprintf('Oblique Domain Fit (RMSE = %.2f km)', fit_res.rmse_km), 'FontWeight', 'bold');
legend('Location', 'northwest');

nexttile; hold on; grid on; box on;
plot(art_true.fp_prof, art_true.h_prof, 'k-', 'LineWidth', 2.5, 'DisplayName', 'True QP Profile');
plot(fit_res.art_fit.fp_prof, fit_res.art_fit.h_prof, 'g--', 'LineWidth', 2.2, 'DisplayName', 'Recovered QP Profile');
xlabel('Plasma Frequency f_p, MHz', 'FontWeight', 'bold');
ylabel('True Height h, km', 'FontWeight', 'bold');
title(sprintf('Recovered: foF2=%.2f MHz, hmF2=%.1f km, ymF2=%.1f km', ...
    fit_res.foF2, fit_res.hmF2, fit_res.ymF2), 'FontWeight', 'bold');
legend('Location', 'northwest');