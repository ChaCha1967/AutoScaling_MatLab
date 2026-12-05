% TEST_QP_ART_OBLIQUE Validation and benchmark script for qp_art_oblique.m
% on the Blissville, NB - Newton, MA path (D = 521.95 km), with direct
% cross-check against PHaRLAP's ART_croft.m.

clear; clc; close all;

% 1. Path & F2 layer parameters (typical mid-latitude Blissville-Newton)
D_km         = 521.95;
R_E          = 6371.2;
foF2         = 5.5;    % MHz
hmF2         = 280.0;  % km
ymF2         = 85.0;   % km
is_half_path = true;   % true -> R' = P'/2 (matches Blissville-Newton ionograms)

f_vec = linspace(1.5, 10.0, 171); % 0.05 MHz step

% 2. Run vectorized QP-ART module
tic;
res = qp_art_oblique(foF2, hmF2, ymF2, D_km, f_vec, is_half_path, R_E);
t_ms = toc * 1000;

fprintf('=== QP-ART Oblique Synthesis (Blissville-Newton, D = %.2f km) ===\n', D_km);
fprintf('Execution time : %.2f ms\n', t_ms);
fprintf('Input QP F2    : foF2 = %.2f MHz, hmF2 = %.1f km, ymF2 = %.1f km\n', foF2, hmF2, ymF2);
fprintf('Extracted      : MOF_F2 = %.3f MHz (R'' = %.2f km, elev = %.2f deg)\n', ...
    res.MOF_F2, res.p_at_MOF, res.elev_at_MOF);
fprintf('                 delay_F2 = %.2f km at f = %.2f MHz\n', res.delay_F2, res.f_delay_F2);
fprintf('Lower ray pts  : %d | Upper (Pedersen) ray pts : %d\n', numel(res.f_low), numel(res.f_high));

% 3. Cross-check against PHaRLAP's ART_croft.m (if available on path)
if exist('ART_croft', 'file') == 2
    n_chk = numel(res.f_low);
    err_gnd = nan(1, n_chk);
    err_grp = nan(1, n_chk);
    scale = 0.5; if ~is_half_path, scale = 1.0; end

    for k = 1:n_chk
        [gnd_ph, grp_ph, ~] = ART_croft(res.elev_low(k), res.f_low(k), foF2, hmF2, ymF2, R_E);
        err_gnd(k) = abs(gnd_ph - D_km);
        err_grp(k) = abs(grp_ph * scale - res.p_low(k));
    end
    fprintf('\n--- Verification vs PHaRLAP ART_croft.m (%d lower-ray pts) ---\n', n_chk);
    fprintf('Max ground-range error : %.6f km\n', max(err_gnd));
    fprintf('Max group-path error   : %.6e km\n', max(err_grp));
else
    fprintf('\n[INFO] PHaRLAP ART_croft.m not on path; skipped cross-check.\n');
end

% 4. Diagnostic 1x2 figure
figure('Name', 'Module 1: QP-ART Oblique Synthesis', 'Color', 'w', 'Position', [150, 150, 1150, 460]);
tiledlayout(1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');

% Panel 1: Synthetic Oblique Ionogram
nexttile; hold on; grid on; box on;
plot(res.f_low,  res.p_low,  'b-',  'LineWidth', 2.2, 'DisplayName', 'Lower ray (QP-ART)');
plot(res.f_high, res.p_high, 'r--', 'LineWidth', 1.8, 'DisplayName', 'Upper / Pedersen ray');
plot(res.MOF_F2, res.p_at_MOF, 'ko', 'MarkerSize', 8, 'MarkerFaceColor', 'y', ...
    'DisplayName', sprintf('MOF_{F2} = %.2f MHz', res.MOF_F2));
plot(res.f_delay_F2, res.delay_F2, 'ms', 'MarkerSize', 8, 'MarkerFaceColor', 'm', ...
    'DisplayName', sprintf('delay_{F2} = %.1f km', res.delay_F2));
xlabel('Oblique Frequency f_{ob}, MHz', 'FontWeight', 'bold');
if is_half_path
    ylabel('Apparent Half-Path R'' = P''/2, km', 'FontWeight', 'bold');
else
    ylabel('Total Group Path P'', km', 'FontWeight', 'bold');
end
title(sprintf('Synthetic Oblique Trace (D = %.1f km)', D_km), 'FontWeight', 'bold');
legend('Location', 'northwest');

% Panel 2: Vertical QP Profile
nexttile; hold on; grid on; box on;
plot(res.fp_prof, res.h_prof, 'k-', 'LineWidth', 2.2, 'DisplayName', 'QP Profile f_p(h)');
plot(foF2, hmF2, 'ro', 'MarkerSize', 8, 'MarkerFaceColor', 'y', ...
    'DisplayName', sprintf('Peak (%.2f MHz, %.0f km)', foF2, hmF2));
xlabel('Plasma Frequency f_p, MHz', 'FontWeight', 'bold');
ylabel('True Height h, km', 'FontWeight', 'bold');
title(sprintf('Vertical QP Layer (hmF2 = %.0f km, ymF2 = %.0f km)', hmF2, ymF2), 'FontWeight', 'bold');
legend('Location', 'northwest');