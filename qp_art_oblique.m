function art_res = qp_art_oblique(foF2, hmF2, ymF2, D_km, f_vec, is_half_path, R_E)
% QP_ART_OBLIQUE Analytical Ray Tracing (ART) for a single spherically-symmetric
% Quasi-Parabolic (QP) F2 layer (Croft & Hoogasian, 1968) with fast homing
% to a target ground range D_km.
%
% Inputs:
%   foF2         : Critical frequency of F2 layer (MHz)
%   hmF2         : Peak height of F2 layer (km)
%   ymF2         : Semi-thickness of F2 layer (km)
%   D_km         : Great-circle ground distance (km), default = 521.95 (Blissville-Newton)
%   f_vec        : [1xN] oblique frequencies to evaluate (MHz). If empty, auto-generated.
%   is_half_path : Logical flag (default = true).
%                  true  -> outputs apparent half-path R' = P'/2 (km)
%                  false -> outputs total group path P' (km)
%   R_E          : Mean Earth radius (km), default = 6371.2
%
% Output:
%   art_res      : Struct with fields:
%                  .f_low, .p_low, .elev_low, .phase_low     (lower ray)
%                  .f_high, .p_high, .elev_high, .phase_high (upper/Pedersen ray)
%                  .MOF_F2, .p_at_MOF, .elev_at_MOF          (MUF nose)
%                  .delay_F2, .f_delay_F2                    (min group delay on lower ray)
%                  .h_prof, .fp_prof, .Ne_prof               (vertical QP profile)
%                  .D_km, .is_half_path, .params

    if nargin < 4 || isempty(D_km),         D_km = 521.95;        end
    if nargin < 5,                          f_vec = [];           end
    if nargin < 6 || isempty(is_half_path), is_half_path = true;  end
    if nargin < 7 || isempty(R_E),          R_E = 6371.2;         end

    path_scale = 1.0;
    if is_half_path
        path_scale = 0.5;
    end

    % Basic physical validity check
    if foF2 <= 0 || ymF2 <= 0 || (hmF2 - ymF2) <= 50
        art_res = empty_art_result(foF2, hmF2, ymF2, D_km, is_half_path);
        return;
    end

    % Default frequency grid if not provided
    if isempty(f_vec)
        f_min = max(1.0, 0.25 * foF2);
        f_max = foF2 * 3.5;
        f_vec = linspace(f_min, f_max, 180);
    else
        f_vec = double(f_vec(:)');
    end

    % Elevation fan for coarse bracketing (degrees)
    elev_fan = linspace(0.5, 89.5, 450);

    n_f = numel(f_vec);
    f_low_list  = nan(1, n_f); p_low_list  = nan(1, n_f); el_low_list  = nan(1, n_f); ph_low_list  = nan(1, n_f);
    f_high_list = nan(1, n_f); p_high_list = nan(1, n_f); el_high_list = nan(1, n_f); ph_high_list = nan(1, n_f);

    last_valid_f = NaN;
    first_skip_f = NaN;

    for i = 1:n_f
        f = f_vec(i);
        [gnd, ~, ~] = croft_art_vec(elev_fan, f, foF2, hmF2, ymF2, R_E);
        valid = ~isnan(gnd);

        if ~any(valid)
            if ~isnan(last_valid_f) && isnan(first_skip_f)
                first_skip_f = f;
            end
            continue;
        end

        % Check if minimum ground range exceeds target D_km (skip zone)
        if min(gnd(valid)) > D_km
            if ~isnan(last_valid_f) && isnan(first_skip_f)
                first_skip_f = f;
            end
            continue;
        end

        % Find sign changes of (gnd - D_km) on valid adjacent pairs
        diff_d = gnd - D_km;
        idx_cross = find(valid(1:end-1) & valid(2:end) & (diff_d(1:end-1) .* diff_d(2:end) <= 0));

        if isempty(idx_cross)
            continue;
        end

        last_valid_f = f;
        roots_el = nan(1, numel(idx_cross));
        roots_gr = nan(1, numel(idx_cross));
        roots_ph = nan(1, numel(idx_cross));

        for k = 1:numel(idx_cross)
            c = idx_cross(k);
            [el_r, gr_r, ph_r] = bisect_elevation(elev_fan(c), elev_fan(c+1), f, foF2, hmF2, ymF2, R_E, D_km);
            roots_el(k) = el_r;
            roots_gr(k) = gr_r;
            roots_ph(k) = ph_r;
        end

        % Sort roots by group path: smallest = lower ray, largest = high (Pedersen) ray
        [roots_gr, s_idx] = sort(roots_gr, 'ascend');
        roots_el = roots_el(s_idx);
        roots_ph = roots_ph(s_idx);

        f_low_list(i)  = f;
        p_low_list(i)  = roots_gr(1) * path_scale;
        el_low_list(i) = roots_el(1);
        ph_low_list(i) = roots_ph(1) * path_scale;

        if numel(roots_gr) >= 2
            f_high_list(i)  = f;
            p_high_list(i)  = roots_gr(end) * path_scale;
            el_high_list(i) = roots_el(end);
            ph_high_list(i) = roots_ph(end) * path_scale;
        end
    end

    % Compact valid rays
    m_low  = ~isnan(p_low_list);
    m_high = ~isnan(p_high_list);

    art_res = struct();
    art_res.f_low     = f_low_list(m_low);
    art_res.p_low     = p_low_list(m_low);
    art_res.elev_low  = el_low_list(m_low);
    art_res.phase_low = ph_low_list(m_low);

    art_res.f_high     = f_high_list(m_high);
    art_res.p_high     = p_high_list(m_high);
    art_res.elev_high  = el_high_list(m_high);
    art_res.phase_high = ph_high_list(m_high);

    % Refine MOF_F2 (MUF nose) via bisection on min_elev(ground_range(f)) = D_km
    [MOF_F2, p_mof, el_mof] = find_mof_bisection(last_valid_f, first_skip_f, foF2, hmF2, ymF2, R_E, D_km, elev_fan);
    art_res.MOF_F2      = MOF_F2;
    art_res.p_at_MOF    = p_mof * path_scale;
    art_res.elev_at_MOF = el_mof;

    % Minimum group delay on lower ray (delay_F2 & f_delay_F2)
    if ~isempty(art_res.p_low)
        [art_res.delay_F2, idx_min_p] = min(art_res.p_low);
        art_res.f_delay_F2 = art_res.f_low(idx_min_p);
    else
        art_res.delay_F2   = NaN;
        art_res.f_delay_F2 = NaN;
    end

    % Vertical QP profile N(h) and fp(h)
    h_base = hmF2 - ymF2;
    h_prof = linspace(max(60.0, h_base - 10.0), hmF2, 150);
    r      = R_E + h_prof;
    rb     = R_E + h_base;
    rm     = R_E + hmF2;
    fp2    = (foF2^2) .* (1.0 - ((r - rm) ./ ymF2).^2 .* (rb ./ r).^2);
    fp2(fp2 < 0 | h_prof < h_base) = 0.0;

    art_res.h_prof       = h_prof;
    art_res.fp_prof      = sqrt(fp2);
    art_res.Ne_prof      = 1.24e4 .* fp2; % electrons / cm^3
    art_res.D_km         = D_km;
    art_res.is_half_path = is_half_path;
    art_res.params       = [foF2, hmF2, ymF2];
end

% =========================================================================
% VECTORIZED CROFT & HOOGASIAN (1968) ANALYTICAL RAY TRACING
% =========================================================================
function [ground, group, phase] = croft_art_vec(elev_deg, freq, fc, hm, ym, re)
    dtor = pi / 180.0;
    F    = freq / fc;
    rb   = re + hm - ym;
    rm   = re + hm;

    elev_r    = elev_deg .* dtor;
    cos_elev  = cos(elev_r);
    sin_elev  = sin(elev_r);
    cos_gamma = (re .* cos_elev) ./ rb;

    % Guard against grazing/non-physical angles
    valid = (cos_gamma < 1.0) & (cos_gamma >= 0.0);
    ground = nan(size(elev_deg));
    group  = nan(size(elev_deg));
    phase  = nan(size(elev_deg));

    if ~any(valid), return; end

    ce = cos_elev(valid);
    se = sin_elev(valid);
    er = elev_r(valid);
    cg = cos_gamma(valid);
    sg = sqrt(1.0 - cg.^2);
    gr = acos(cg);

    A = 1.0 - 1.0/(F^2) + (rb / (F * ym))^2;
    B = -2.0 * rm * (rb^2) / ((F * ym)^2);
    C = (rb * rm / (F * ym))^2 - (re^2) .* (ce.^2);

    disc = B^2 - 4.0 * A .* C;

    refl = (disc > 0.0) & (A > 0.0) & (C > 0.0);
    if ~any(refl), return; end

    ce = ce(refl); se = se(refl); er = er(refl);
    sg = sg(refl); gr = gr(refl);
    C  = C(refl);  disc = disc(refl);

    sqrt_A = sqrt(A);
    sqrt_C = sqrt(C);

    % Croft & Hoogasian (1968), Eqs. (6a), (6b), (6c)
    arg_gnd = disc ./ (4.0 .* C .* (sg + sqrt_C ./ rb + 0.5 .* B ./ sqrt_C).^2);
    arg_grp = disc ./ (2.0 .* A .* rb + B + 2.0 .* rb .* sqrt_A .* sg).^2;
    arg_ph1 = disc ./ (4.0 .* (A .* rb + 0.5 .* B + sqrt_A .* rb .* sg).^2);

    gnd_v = 2.0 * re .* ((gr - er) - 0.5 * re .* ce ./ sqrt_C .* log(arg_gnd));
    grp_v = 2.0 .* (rb .* sg - re .* se + (1.0 / A) .* ...
            (-rb .* sg - B / (4.0 * sqrt_A) .* log(arg_grp)));
    ph_v  = -2.0 * re .* se + 0.5 * B .* (log(arg_ph1) ./ sqrt_A + log(arg_gnd) .* (rm ./ sqrt_C));

    % Map back to full elevation vector
    idx_valid = find(valid);
    idx_refl  = idx_valid(refl);
    ground(idx_refl) = gnd_v;
    group(idx_refl)  = grp_v;
    phase(idx_refl)  = ph_v;
end

% =========================================================================
% FAST BISECTION FOR EXACT HOMING ELEVATION
% =========================================================================
function [el_mid, gr_mid, ph_mid] = bisect_elevation(el_a, el_b, freq, fc, hm, ym, re, D_km)
    [ga, ~, ~] = croft_art_vec(el_a, freq, fc, hm, ym, re);
    fa = ga - D_km;

    for iter = 1:18
        el_mid = 0.5 * (el_a + el_b);
        [gm, gr_mid, ph_mid] = croft_art_vec(el_mid, freq, fc, hm, ym, re);
        fm = gm - D_km;
        if isnan(fm) || abs(fm) < 1e-4
            break;
        end
        if fa * fm <= 0
            el_b = el_mid;
        else
            el_a = el_mid;
            fa   = fm;
        end
    end
end

% =========================================================================
% EXACT MOF_F2 (NOSE) REFINEMENT VIA BISECTION
% =========================================================================
function [MOF_F2, p_mof, el_mof] = find_mof_bisection(f_lo, f_hi, fc, hm, ym, re, D_km, elev_fan)
    if isnan(f_lo)
        MOF_F2 = NaN; p_mof = NaN; el_mof = NaN;
        return;
    end
    if isnan(f_hi)
        % Expand upper bound until skip zone is reached
        f_hi = f_lo;
        for k = 1:12
            f_hi = f_hi * 1.15;
            [gnd, ~, ~] = croft_art_vec(elev_fan, f_hi, fc, hm, ym, re);
            valid = ~isnan(gnd);
            if ~any(valid) || min(gnd(valid)) > D_km
                break;
            end
        end
    end

    for iter = 1:14
        f_mid = 0.5 * (f_lo + f_hi);
        [gnd, ~, ~] = croft_art_vec(elev_fan, f_mid, fc, hm, ym, re);
        valid = ~isnan(gnd);
        if any(valid) && min(gnd(valid)) <= D_km
            f_lo = f_mid;
        else
            f_hi = f_mid;
        end
        if (f_hi - f_lo) < 0.002
            break;
        end
    end

    MOF_F2 = f_lo;
    [gnd, grp, ~] = croft_art_vec(elev_fan, MOF_F2, fc, hm, ym, re);
    valid = ~isnan(gnd);
    if any(valid)
        [~, idx_min] = min(abs(gnd(valid) - D_km));
        idx_v  = find(valid);
        p_mof  = grp(idx_v(idx_min));
        el_mof = elev_fan(idx_v(idx_min));
    else
        p_mof = NaN; el_mof = NaN;
    end
end

function art_res = empty_art_result(foF2, hmF2, ymF2, D_km, is_half_path)
    art_res = struct('f_low', [], 'p_low', [], 'elev_low', [], 'phase_low', [], ...
                     'f_high', [], 'p_high', [], 'elev_high', [], 'phase_high', [], ...
                     'MOF_F2', NaN, 'p_at_MOF', NaN, 'elev_at_MOF', NaN, ...
                     'delay_F2', NaN, 'f_delay_F2', NaN, ...
                     'h_prof', [], 'fp_prof', [], 'Ne_prof', [], ...
                     'D_km', D_km, 'is_half_path', is_half_path, 'params', [foF2, hmF2, ymF2]);
end