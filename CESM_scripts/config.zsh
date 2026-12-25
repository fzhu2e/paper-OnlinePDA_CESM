#!/bin/zsh
# ==============================================
# Settings of the two-phase online PDA runs (sourced by run_SR.zsh, run_FR.zsh, and run_online_DA.zsh via lib.zsh)
# Edit the site settings below to run on another machine/account.
# ==============================================

# ==============================================
# Site settings
# ----------------------------------------------
account=${ACCOUNT:-UAZN0050}
priority=${PRIORITY:-regular}  # PBS job_priority of the model runs (regular or premium)
codebase=/glade/campaign/cesm/development/palwg/cesm_tags/iCESM1.3.1
res=ne30_g16
mach=derecho
compset=1850_CAM50_CLM40%SP_CICE_POP2_RTM_SGLC_SWAV
casename_prefix=b.e13.B1850C5CN.ne30_g16.icesm131_ihesp
# NOTE: keep the case names (FR = SR + '_fixed') <= 107 characters. CLM and RTM in iCESM1.3.1 cut their history
# file names (<case>.clm2.h0.YYYY-MM.nc) at 126 characters: a longer name loses the '.nc' (st_archive then skips
# the files, which stay in RUNDIR), and > 110 characters also loses the last month digit of the CLM files, which
# then overwrite each other (only 2 months per year survive).
case_root=/glade/work/fengzhu/CESM_cases
output_root=/glade/derecho/scratch/fengzhu/CESM_output
# raw output (short-term archive) of the SR & FR runs, and their timeseries
archive_root=/glade/derecho/scratch/${USER}/CESM_output/archive  # scratch is purged; keep the timeseries (ts_root) elsewhere
# the timeseries (and copies of the rest/ & logs/ folders of the archive) of the runs: <ts_root>/<casename>
ts_root=${TS_ROOT:-/lustre/desc1/p/uazn0050/fengzhu/CESM_output/timeseries}
ts_staging_root=${TS_STAGING_ROOT:-/glade/derecho/scratch/fengzhu/x4c/gen_ts}  # ~6 TB per 100-yr case at the peak; set TS_STAGING_ROOT to stage elsewhere (e.g., lustre)
# where the restart files of the free runs are: ${rest_root}/<casename>/rest/<date>-00000
rest_root=${REST_ROOT:-${ts_root}}
# symlinks to the restart directories are made here, as RUN_REFDIR
rest_link_root=/glade/derecho/scratch/fengzhu/restoring
# the restoring target files (~700 MB each); they are read by POP during the whole run, so keep them on a non-purged disk
target_dir=${TARGET_DIR:-${scripts_dir:h}/restoring_targets}
# a python with xarray, dask, netCDF4, and cftime (and x4c & mpi4py for gen_ts.py)
python=${PYTHON:-/glade/work/fengzhu/conda-envs/x4c-py313/bin/python}
# where run_SR.zsh/run_FR.zsh create the restoring targets (~30 GB of memory for the SR target):
#   empty: locally; otherwise via ssh on this host (e.g., the node of a Jupyter session),
#   attached to the PBS job TARGET_JOBID on that node
target_host=${TARGET_HOST:-}
target_jobid=${TARGET_JOBID:-}
# the PBS job that makes the FR target and creates, builds & submits the FR case (sr2fr.pbs)
chain_queue=develop
chain_select='select=1:ncpus=16:mem=32GB'
chain_walltime=06:00:00
# the PBS jobs that generate the timeseries at the end of each run (gen_ts.pbs), one job per group of components
gen_ts=1
gen_ts_comp_groups=('ocn' 'atm ice' 'lnd rof')
gen_ts_walltimes=(04:00:00 02:00:00 01:00:00)  # one per group; a 100-yr run takes ~1.8 h (ocn), ~1 h (atm ice), ~0.5 h (lnd rof)
gen_ts_queue=main
gen_ts_select='select=1:ncpus=128:mpiprocs=1'
gen_ts_priority=premium  # job_priority of gen_ts.pbs; regular jobs waited ~1 day for a free node
ts_nyrs=50       # years per timeseries file
# ==============================================

# ==============================================
# Experiment settings (Section 2 of the manuscript)
# ----------------------------------------------
tau_days=${TAU_DAYS:-20}  # restoring timescale (days); the case names carry tau<1/tau_days>, e.g., tau0.05 for 20 days,
                          # and the mask is restoring_mask_maxLev1_tau<1/tau_days>_TEMP.nc (created if missing)
sr_nyrs=100      # length of the SR run
fr_nyrs=100      # length of the FR run
eq_nyrs=50       # the last eq_nyrs of the SR run define the quasi-equilibrium state x_eq for the FR target
stop_n=10        # years per job segment
# SST & SSS are both restored (POP pt_interior & s_interior restoring): toward the offline PDA posterior in SR, and with
# fixed tendencies in FR (forcing_pt_interior_fixed.F90 & forcing_s_interior_fixed.F90), with the same tau;
# the SALT targets are in psu, converted to the model units (g/g) by s_interior_data_renorm
pop_dt_count=${POP_DT_COUNT:-}  # if set, POP dt_count (time steps per day; default 23) in user_nl_pop of the SR case,
                                # inherited by its FR case (a larger value is more stable)

# The pseudoproxy experiments: the truth run, the pseudoproxy noise level R, and the four prior members
#   P490: the P-case (R=0.01); N490: the N-case (R=4.00); `P` and `N` are accepted as their short names
# The offline PDA is notebooks/ppe_490ppm_DA_R{0.01,4.00}_loc10000.ipynb (recons/recon_Plio490ppm_R*_loc10000*.nc)
typeset -A exp_truth exp_R exp_members exp_alias
exp_truth[P490]=490ppm; exp_R[P490]=0.01; exp_members[P490]='1xCO2 2xCO2 350ppm 400ppm'
exp_truth[N490]=490ppm; exp_R[N490]=4.00; exp_members[N490]='1xCO2 2xCO2 350ppm 400ppm'
exp_alias[P]=P490; exp_alias[N]=N490
# Case names:
#   SR: pW.Plio<member>.<exp>.SR_<restored fields>[.tau<N>][tag], e.g., pW.Plio350ppm.N490.SR_TS.mpost,
#       or pW.Plio1xCO2.P490.SR_TS.tau5.mpost for tau = 5 days (the default tau = 20 days is not in the names)
#   FR: the same with FR; restored fields: TS (SST & SSS) or T (SST only, --no-salt)
#   targets: restoring_target_<exp>_<member>_<SR|FR>_<fields>[_tau<N>][tag]_<TEMP|SALT>.nc

# The free runs of the prior members:
#   member_date:    the SR run branches from the free run at this date
#   member_years:   the last 50 years of the free run before the branch date (the prior of the offline PDA;
#                   with --no-mpost, their seasonal cycle is superimposed on the SR target)
#   member_ts:      the monthly TEMP files of the free run (glob)
typeset -A member_date member_years member_ts
ts_ppc=/glade/campaign/cgd/ppc/fengzhu/CESM_output/timeseries  # where the timeseries of the 1xCO2 & 2xCO2 free runs are
member_date[1xCO2]=1011-01-01;  member_years[1xCO2]='951 1000'
member_date[2xCO2]=0451-01-01;  member_years[2xCO2]='401 450'
member_date[350ppm]=0881-01-01; member_years[350ppm]='831 880'
member_date[400ppm]=0901-01-01; member_years[400ppm]='851 900'
member_date[490ppm]=0621-01-01; member_years[490ppm]='571 620'
member_ts[1xCO2]="${ts_ppc}/b.e13.B1850C5CN.ne30_g16.icesm13_ihesp.midPliocene.1x.001/ocn/proc/tseries/*/*.pop.h.TEMP.*.nc"
member_ts[2xCO2]="${ts_ppc}/b.e13.B1850C5CN.ne30_g16.icesm13_ihesp.midPliocene.2x.001/ocn/proc/tseries/*/*.pop.h.TEMP.*.nc"
for m in 350ppm 400ppm 490ppm; do
  member_ts[$m]="${ts_root}/${casename_prefix}.pW.Plio_${m}/ocn/proc/tseries/*/*.pop.h.TEMP.*.nc"
done
# ==============================================

# ==============================================
# set_exp <P|N> <member> [tag] [recon]
#   Set the case names, dates, and target files of the SR and FR runs for one member.
#   An optional tag is appended to the case names (e.g., ".v2") to avoid clashing with existing cases.
#   An optional recon file replaces the default offline PDA reconstruction of the experiment.
# ----------------------------------------------
set_exp() {
  exp=$1 member=$2 tag=${3:-} recon=${4:-}
  [[ -n ${exp_alias[$exp]} ]] && exp=${exp_alias[$exp]}
  if [[ -z ${exp_R[$exp]} ]]; then
    print_error ">>> Unknown experiment: ${exp} (P or N)"; return 1
  fi
  if [[ " ${exp_members[$exp]} " != *" ${member} "* ]]; then
    print_error ">>> Unknown member for ${exp}-case: ${member} (${exp_members[$exp]})"; return 1
  fi

  R=${exp_R[$exp]}
  tau_tag=tau$(printf '%.3g' $((1.0 / tau_days)))
  recon_file=${recon:-${scripts_dir:h}/recons/recon_Plio${exp_truth[$exp]}_R${R}_loc10000.nc}
  recon_file=${recon_file:A}
  # the monthly reconstruction next to it (recon_*_monthly.nc), whose members are the SR targets
  recon_monthly_file=${recon_file:r}_monthly.nc

  free_case=${casename_prefix}.pW.Plio_${member}
  free_date=${member_date[$member]}
  free_years=(${=member_years[$member]})
  free_ts=${member_ts[$member]}
  free_ts_salt=${free_ts/.TEMP./.SALT.}  # the SALT files of the free run

  local syr=$((10#${free_date%%-*}))
  fr_date=$(printf '%04d-01-01' $((syr + sr_nyrs)))
  local fields=T
  (( ${salt:-1} )) && fields=TS
  local tau_part=''
  (( tau_days == 20 )) || tau_part=tau${tau_days}
  local base=pW.Plio${member}.${exp}
  sr_case=${base}.SR_${fields}${tau_part:+.${tau_part}}${tag}
  fr_case=${base}.FR_${fields}${tau_part:+.${tau_part}}${tag}
  local tgt=${target_dir}/restoring_target_${exp}_${member}
  sr_target=${tgt}_SR_${fields}${tau_part:+_${tau_part}}${tag}_TEMP.nc
  sr_target_salt=${tgt}_SR_${fields}${tau_part:+_${tau_part}}${tag}_SALT.nc
  fr_target=${tgt}_FR_${fields}${tau_part:+_${tau_part}}${tag}_TEMP.nc
  fr_target_salt=${tgt}_FR_${fields}${tau_part:+_${tau_part}}${tag}_SALT.nc
  (( ${#fr_case} <= 107 )) || print_warning ">>> The FR case name has ${#fr_case} characters (> 107); its CLM/RTM history file names will be truncated (see casename_prefix)"
  # x_eq: the last eq_nyrs of the SR run, read from its short-term archive
  eq_years=($((syr + sr_nyrs - eq_nyrs)) $((syr + sr_nyrs - 1)))
  eq_files=${SR_TEMP_FILES:-${archive_root}/${sr_case}/ocn/hist/${sr_case}.pop.h.????-??.nc}

  sr_years=(${syr} $((syr + sr_nyrs - 1)))
  fr_years=($((syr + sr_nyrs)) $((syr + sr_nyrs + fr_nyrs - 1)))
}
# ==============================================
