% =========================================================================
% RUN_CADI_OUT_PAIR2MAT
% Wrapper script to batch-convert paired *_ion.mat and *_pol.mat files
% into standardized 192x96x3 training tensors (filtered and original noisy).
% =========================================================================
clear; clc;

% Source directory containing *_ion.mat and *_pol.mat pairs
ion_dir = 'N:\cadi_synced';
pol_dir = ''; % Empty -> automatically uses the same folder as ion_dir

% Target output directory for training dataset
out_dir = 'N:\cadi_synced_out_test'; 
% out_dir = 'N:\cadi_synced_out'; 

% Mask expansion parameters
nCell_Y_mask   = 2;  % Expansion width in pixels
dirCell_Y_mask = -1; % -1: down from upper edge, 0: symmetric, +1: up

% 1. Generate FILTERED dataset (*.mat, slices 5:8, 11:12)
fprintf('--- Step 1/2: Generating FILTERED tensors (*.mat) ---\n');
unproc_filt = cadi_out_pair2mat(ion_dir, pol_dir, out_dir, nCell_Y_mask, dirCell_Y_mask, true);

% 2. Generate ORIGINAL NOISY dataset (*o.mat, slices 1:4, 9:10)
fprintf('\n--- Step 2/2: Generating ORIGINAL NOISY tensors (*o.mat) ---\n');
unproc_orig = cadi_out_pair2mat(ion_dir, pol_dir, out_dir, nCell_Y_mask, dirCell_Y_mask, false);

fprintf('\nDone. Unprocessed counts -> Filtered: %d | Noisy: %d\n', unproc_filt, unproc_orig);