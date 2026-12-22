function [sD, meta] = cadi_load_summary_with_qc(outBaseDir, sStation, targetYear, modelLabel, opts)
% CADI_LOAD_SUMMARY_WITH_QC Loads a read-only Base Summary (flat -v7.3 MAT in
% <outBaseDir>/<Station>/base_<polanTag>/) and merges it with the matching
% lightweight QC Sidecar (<outBaseDir>/<Station>/<Year>_stat_<polanTag>_<qcTag>/).
%
% Validates exact alignment (N_total, dtFirst, dtLast, fNameFirst, fNameLast,
% and fNamesHash) between Base Summary and QC Sidecar to prevent silent drift
% or cross-version mixing.
%
% Inputs:
%   outBaseDir : Root CADI processing directory (e.g. 'N:/cadi_proc/')
%   sStation   : 2-char station code (e.g. 'RB')
%   targetYear : 4-digit numeric year (e.g. 2009)
%   modelLabel : Model label (e.g. '3ch-noisy-only')
%   opts       : Optional struct:
%                .polanTag   - POLAN/physics tag (default: 'p1')
%                .qcTag      - QC threshold tag  (default: 'qc2')
%                .baseFields - cellstr of Base Summary variables to load
%                              (default: {} = load all variables). When set,
%                              'dt' and 'fNames' are automatically included
%                              for signature verification.
%                .requireQC  - logical (default: true). When false, loads
%                              Base Summary only.
%
% Outputs:
%   sD   : Merged struct containing requested Base Summary variables plus
%          QC fields (qualityCategory, qcFlags, qcFlagNames, qcVersion,
%          qcTag, polanTag, runTag, qcOpts).
%   meta : Struct with resolved file paths (baseDir, statDir, baseFile,
%          qcFile, polanTag, qcTag, runTag, qcVersion, N_total).

    if nargin < 5 || isempty(opts), opts = struct(); end
    polanTag = normalize_tag(get_opt(opts, 'polanTag', 'p1'), 'p1');
    qcTag    = normalize_tag(get_opt(opts, 'qcTag',    'qc2'), 'qc2');
    runTag   = sprintf('%s_%s', polanTag, qcTag);

    baseFields = get_opt(opts, 'baseFields', {});
    requireQC  = logical(get_opt(opts, 'requireQC', true));

    sYear     = sprintf('%04d', targetYear);
    safeLabel = strrep(strrep(char(string(modelLabel)), '-', '_'), ' ', '_');

    baseDir  = fullfile(outBaseDir, sStation, sprintf('base_%s', polanTag));
    statDir  = fullfile(outBaseDir, sStation, sprintf('%s_stat_%s', sYear, runTag));
    baseFile = fullfile(baseDir, sprintf('CADI_Summary_%s_%s_%s.mat', sStation, sYear, safeLabel));
    qcFile   = fullfile(statDir, sprintf('CADI_QC_%s_%s_%s_%s.mat', sStation, sYear, safeLabel, runTag));

    meta = struct( ...
        'polanTag',  polanTag, ...
        'qcTag',     qcTag, ...
        'runTag',    runTag, ...
        'baseDir',   baseDir, ...
        'statDir',   statDir, ...
        'baseFile',  baseFile, ...
        'qcFile',    qcFile, ...
        'qcVersion', '', ...
        'N_total',   0);

    if ~isfile(baseFile)
        error('cadi_load_summary_with_qc:MissingBaseSummary', ...
              'Base Summary file not found for "%s" (polanTag="%s"): %s', ...
              modelLabel, polanTag, baseFile);
    end

    % Load flat -v7.3 Base Summary (partial load if baseFields specified)
    if isempty(baseFields)
        sD = load(baseFile);
    else
        reqVars = unique([reshape(cellstr(baseFields), 1, []), {'dt', 'fNames'}], 'stable');
        w = warning('off', 'MATLAB:load:variableNotFound');
        sD = load(baseFile, reqVars{:});
        warning(w);
    end

    if ~isfield(sD, 'dt') || ~isfield(sD, 'fNames')
        error('cadi_load_summary_with_qc:InvalidBaseSchema', ...
              'Base Summary %s must be flat -v7.3 format containing ''dt'' and ''fNames''.', baseFile);
    end

    sD.fNames = string(sD.fNames(:));
    N_base    = numel(sD.fNames);
    meta.N_total = N_base;

    if ~requireQC
        return;
    end

    if ~isfile(qcFile)
        error('cadi_load_summary_with_qc:MissingQCSidecar', ...
              'QC Sidecar file not found for "%s" (runTag="%s"): %s\nRun cadi_analyze_annual_stats with polanTag="%s", qcTag="%s" first.', ...
              modelLabel, runTag, qcFile, polanTag, qcTag);
    end

    qc = load(qcFile);

    % Verify strict alignment between Base Summary and QC Sidecar
    if ~isfield(qc, 'qualityCategory') || ~isfield(qc, 'N_total')
        error('cadi_load_summary_with_qc:InvalidQCSchema', ...
              'QC Sidecar %s is missing required fields (qualityCategory, N_total).', qcFile);
    end

    if double(qc.N_total) ~= N_base || numel(qc.qualityCategory) ~= N_base
        error('cadi_load_summary_with_qc:LengthMismatch', ...
              'Base Summary (%d) and QC Sidecar (%d) length mismatch for "%s" (%s). Rebuild QC Sidecar.', ...
              N_base, double(qc.N_total), modelLabel, runTag);
    end

    if N_base > 0
        sigHash = compute_fnames_hash(sD.fNames);
        sameFirst = strcmp(char(sD.fNames(1)),   char(string(qc.fNameFirst)));
        sameLast  = strcmp(char(sD.fNames(end)), char(string(qc.fNameLast)));
        sameHash  = isfield(qc, 'fNamesHash') && (double(qc.fNamesHash) == sigHash);
        sameDt1   = (isnat(sD.dt(1))   && isnat(qc.dtFirst)) || (sD.dt(1)   == qc.dtFirst);
        sameDtEnd = (isnat(sD.dt(end)) && isnat(qc.dtLast))  || (sD.dt(end) == qc.dtLast);

        if ~(sameFirst && sameLast && sameHash && sameDt1 && sameDtEnd)
            error('cadi_load_summary_with_qc:SignatureMismatch', ...
                  ['Base Summary and QC Sidecar signature mismatch for "%s" (%s).\n' ...
                   'Base Summary was likely rebuilt after QC Sidecar was generated. Re-run cadi_analyze_annual_stats to refresh QC Sidecar.'], ...
                  modelLabel, runTag);
        end
    end

    % Merge QC fields onto Base Summary struct
    sD.qualityCategory = double(qc.qualityCategory(:));
    if isfield(qc, 'qcFlags'),     sD.qcFlags     = qc.qcFlags(:);  end
    if isfield(qc, 'qcFlagNames'), sD.qcFlagNames = qc.qcFlagNames; end
    if isfield(qc, 'qcVersion'),   sD.qcVersion   = char(string(qc.qcVersion)); else, sD.qcVersion = 'unknown'; end
    if isfield(qc, 'qcTag'),       sD.qcTag       = char(string(qc.qcTag));     else, sD.qcTag     = qcTag;     end
    if isfield(qc, 'polanTag'),    sD.polanTag    = char(string(qc.polanTag));  else, sD.polanTag  = polanTag;  end
    if isfield(qc, 'runTag'),      sD.runTag      = char(string(qc.runTag));    else, sD.runTag    = runTag;    end
    if isfield(qc, 'qcOpts'),      sD.qcOpts      = qc.qcOpts;      end

    meta.qcVersion = sD.qcVersion;
end

function val = get_opt(opts, name, defaultVal)
    if isfield(opts, name) && ~isempty(opts.(name))
        val = opts.(name);
    else
        val = defaultVal;
    end
end

function tag = normalize_tag(rawTag, defaultTag)
    tag = strtrim(char(string(rawTag)));
    while ~isempty(tag) && tag(1) == '_'
        tag = tag(2:end);
    end
    if isempty(tag)
        tag = defaultTag;
    end
end

function h = compute_fnames_hash(fNames)
    if isempty(fNames)
        h = 0;
        return;
    end
    cAll = double(char(strjoin(string(fNames(:)), '|')));
    idx  = 1:numel(cAll);
    h    = mod(sum(cAll .* mod(idx, 1000003)), 9007199254740991);
end
