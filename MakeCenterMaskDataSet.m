% % STAGE 1 (Prepare mat data for 'center' Y_Mask
% ion_dir = 'N:\cadi_synced';
% pol_dir = '';                            % Uses the same folder as ion_dir
% out_dir = 'N:\cadi_synced_out_center';   % New folder to keep N:\cadi_synced_out intact
% 
% nCell_Y_mask   = 2;   % Disk radius in pixels (2 -> ~5 px thick; use 1 for ~3 px thick)
% dirCell_Y_mask = 0;   % 0 = symmetric / centered around david_pts_virtual
% 
% % IMPORTANT: Run BOTH filtered (*.mat) and noisy (*o.mat)!
% cadi_out_pair2mat(ion_dir, pol_dir, out_dir, nCell_Y_mask, dirCell_Y_mask, true);
% cadi_out_pair2mat(ion_dir, pol_dir, out_dir, nCell_Y_mask, dirCell_Y_mask, false);

% % STAGE 2 (Training on 'cener' Y_mask)
% dataset_dir = 'N:\cadi_synced_out_center';
% model_out   = fullfile(dataset_dir, 'cadi_unet_3ch_noisy_only_center.mat');
% strategy    = '3ch_noisy_only';
% 
% [trainedNet, trainInfo, splitData] = cadi_train_unet(dataset_dir, model_out, strategy);

% % STAGE 3 (Evaluation for 'top','center','bottom')
% valResults = cadi_evaluate_model_profile(model_out, 0.5, 15, 'top');
% valResults = cadi_evaluate_model_profile(model_out, 0.5, 15, 'center');
% valResults = cadi_evaluate_model_profile(model_out, 0.5, 15, 'bottom');