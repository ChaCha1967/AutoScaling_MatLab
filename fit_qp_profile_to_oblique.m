function fit_res = fit_qp_profile_to_oblique(f_obs, p_obs, D_km, is_half_path, p0, MOF_obs)
% FIT_QP_PROFILE_TO_OBLIQUE Heuristic fitting of a spherically-symmetric
% Quasi-Parabolic (QP) F2 layer (foF2, hmF2, ymF2) directly in the oblique
% ionogram domain using analytical ray tracing (qp_art_oblique.m).
%
% Inputs:
%   f_obs        : [1xN] observed oblique frequencies on lower ray (MHz)
%   p_obs        : [1xN] observed apparent half-path R'=P'/2 or total P' (km)
%   D_km         : Great-circle ground distance (km), default = 521.95
%   is_half_path : Logical flag (default = true -> R' = P'/2)
%   p0           : Optional initial guess [foF2, hmF2, ymF2]. If empty, auto-estimated.
%   MOF_obs      : Optional observed MOF_F2 (MHz). If empty, uses max(f_obs) as lower bound.
%
% Output:
%   fit_res      : Struct with fitted parameters (.foF2, .hmF2, .ymF2),
%                  residuals (.rmse_km, .mae_km), initial guess (.p0),
%                  synthesized oblique trace (.art_fit), and convergence info.

    if nargin < 3 || isempty(D_km),         D_km = 521.95;       end
    if nargin < 4 || isempty(is_half_path), is_half_path = true; end
    if nargin < 5,                          p0 = [];             end
    if nargin < 6,                          MOF_obs = [];        end

    R_E = 6371.2;

    % 1. Clean and sort observed trace points
    f_obs = double(f_obs(:)');
    p_obs = double(p_obs(:)');
    valid = ~isnan(f_obs) & ~isnan(p_obs) & (f_obs > 0.5) & (p_obs > 0);
    f_obs = f_obs(valid);
    p_obs = p_obs(valid);

    if numel(f_obs) < 4
        error('fit_qp_profile_to_oblique:TooFewPoints', 'Need at least 4 valid oblique trace points.');
    end

    [f_obs, s_idx] = sort(f_obs, 'ascend');
    p_obs = p_obs(s_idx);

    % Subsample to <= 25 points for fast optimization
    if numel(f_obs) > 25
        idx_sub = round(linspace(1, numel(f_obs), 25));
        f_fit = f_obs(idx_sub);
        p_fit = p_obs(idx_sub);
    else
        f_fit = f_obs;
        p_fit = p_obs;
    end

    % 2. Smart heuristic initial guess via Breit-Tuve / Martyn equivalence
    if isempty(p0)
        p0 = estimate_initial_qp(f_obs, p_obs, D_km, is_half_path, R_E);
    else
        p0 = double(p0(:)');
    end

    % Physical bounds: [foF2 (MHz), hmF2 (km), ymF2 (km)]
    lb = [1.5, 180.0, 30.0];
    % ub = [18.0, 480.0, 180.0];
    ub = [18.0, 450.0, 130.0];
    p0 = min(max(p0, lb + 1e-2), ub - 1e-2);

    % 3. Nelder-Mead optimization (no extra toolbox required)
    hist_iter   = [];
    hist_feval  = [];
    hist_cost   = [];
    hist_params = [];

    function stop = record_history(x_cur, optimValues, state)
        stop = false;
        if strcmp(state, 'iter')
            hist_iter(end+1, 1)   = optimValues.iteration;  %#ok<AGROW>
            hist_feval(end+1, 1)  = optimValues.funccount;  %#ok<AGROW>
            hist_cost(end+1, 1)   = optimValues.fval;       %#ok<AGROW>
            hist_params(end+1, :) = x_cur(:)';              %#ok<AGROW>
        end
    end

    opts = optimset('Display', 'off', 'MaxIter', 250, 'MaxFunEvals', 600, ...
                    'TolX', 1e-3, 'TolFun', 1e-3, 'OutputFcn', @record_history);

    t_start = tic;
    cost_fn = @(p) oblique_cost_function(p, f_fit, p_fit, D_km, is_half_path, R_E, lb, ub, MOF_obs);
    [p_opt, fval, exitflag, output] = fminsearch(cost_fn, p0, opts);
    elapsed_s = toc(t_start);

    % 4. Generate full high-resolution synthetic trace for the fitted profile
    f_dense = linspace(max(1.0, min(f_obs) * 0.9), max(f_obs) * 1.15, 160);
    art_fit = qp_art_oblique(p_opt(1), p_opt(2), p_opt(3), D_km, f_dense, is_half_path, R_E);

    % Compute exact residuals on all input points
    p_pred = nan(size(f_obs));
    if numel(art_fit.f_low) >= 2
        in_rng = (f_obs >= min(art_fit.f_low)) & (f_obs <= max(art_fit.f_low));
        p_pred(in_rng) = interp1(art_fit.f_low, art_fit.p_low, f_obs(in_rng), 'pchip');
    end
    err_km = p_pred - p_obs;
    ok_err = ~isnan(err_km);

    fit_res = struct();
    fit_res.foF2        = p_opt(1);
    fit_res.hmF2        = p_opt(2);
    fit_res.ymF2        = p_opt(3);
    fit_res.p0          = p0;
    fit_res.f_obs       = f_obs;
    fit_res.p_obs       = p_obs;
    fit_res.p_pred      = p_pred;
    fit_res.rmse_km     = sqrt(mean(err_km(ok_err).^2));
    fit_res.mae_km      = mean(abs(err_km(ok_err)));
    fit_res.n_matched   = sum(ok_err);
    fit_res.n_total     = numel(f_obs);
    fit_res.cost        = fval;
    fit_res.exitflag    = exitflag;
    fit_res.iterations  = output.iterations;
    fit_res.funcCount   = output.funcCount;
    fit_res.elapsed_sec = elapsed_s;
    fit_res.history     = struct('iter', hist_iter, 'funcCount', hist_feval, ...
                                 'cost', hist_cost, 'params', hist_params);
    fit_res.art_fit     = art_fit;
end

% =========================================================================
% COST FUNCTION IN OBLIQUE DOMAIN
% =========================================================================
function J = oblique_cost_function(p, f_fit, p_fit, D_km, is_half_path, R_E, lb, ub, MOF_obs)
    foF2 = p(1); hmF2 = p(2); ymF2 = p(3);

    % Soft quadratic barrier for physical bounds and base height >= 100 km
    pen = 0.0;
    if any(p < lb), pen = pen + 1e4 * sum((lb - p(p < lb)).^2) + 1e3; end
    if any(p > ub), pen = pen + 1e4 * sum((p(p > ub) - ub).^2) + 1e3; end
    h_base = hmF2 - ymF2;
    if h_base < 100.0
        pen = pen + 1e3 * (100.0 - h_base)^2 + 500.0;
    end
    if pen > 0
        J = 1e4 + pen;
        return;
    end

    % Evaluate QP-ART strictly at the observed frequencies
    art = qp_art_oblique(foF2, hmF2, ymF2, D_km, f_fit, is_half_path, R_E);

    if numel(art.f_low) < 2 || isnan(art.MOF_F2)
        J = 1e4;
        return;
    end

    % Match simulated lower ray to observed frequencies
    [~, loc] = ismember(f_fit, art.f_low);
    matched = (loc > 0);
    n_miss  = sum(~matched);

    if sum(matched) < 2
        J = 1e4 + 500.0 * n_miss;
        return;
    end

    res_p = art.p_low(loc(matched)) - p_fit(matched);
    mse_p = mean(res_p.^2);

    % Penalize frequencies that fell into skip zone (MOF_sim < max(f_fit))
    pen_skip = 0.0;
    if n_miss > 0
        f_miss_max = max(f_fit(~matched));
        pen_skip = 400.0 * n_miss + 2000.0 * max(0.0, f_miss_max - art.MOF_F2)^2;
    end

    % Optional explicit MOF_obs matching (e.g. from DST-IIP edge detector)
    pen_mof = 0.0;
    if ~isempty(MOF_obs) && ~isnan(MOF_obs)
        pen_mof = 1500.0 * (art.MOF_F2 - MOF_obs)^2;
    end

    J = mse_p + pen_skip + pen_mof;
end

% =========================================================================
% HEURISTIC INITIAL GUESS FROM EQUIVALENT VERTICAL PROJECTION
% =========================================================================
function p0 = estimate_initial_qp(f_obs, p_obs, D_km, is_half_path, R_E)
    if is_half_path
        L = p_obs;
    else
        L = 0.5 .* p_obs;
    end

    theta  = D_km / (2.0 * R_E);
    sin_th = sin(theta);
    cos_th = cos(theta);

    r_v      = R_E * cos_th + sqrt(max(1.0, L.^2 - (R_E * sin_th)^2));
    h_v      = r_v - R_E;
    sin_phi0 = (R_E * sin_th) ./ max(1.0, L);
    cos_eff  = sqrt(max(0.05, 1.0 - (1.08 .* sin_phi0).^2));
    f_v      = f_obs .* cos_eff;

    foF2_0 = max(2.0, min(16.0, max(f_v) * 1.02));
    h_min  = min(h_v);
    ymF2_0 = 80.0;
    hmF2_0 = max(200.0, min(420.0, h_min + 0.7 * ymF2_0));

    p0 = [foF2_0, hmF2_0, ymF2_0];
end