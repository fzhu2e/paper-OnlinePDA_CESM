#!/bin/zsh
# ==============================================
# Shared functions of run_SR.zsh and run_FR.zsh
# ==============================================
source ${scripts_dir}/print_colors.zsh
source ${scripts_dir}/config.zsh

usage() {
  cat << EOF
Usage: ${ZSH_ARGZERO:t} [options] <P|N> <member>
  P|N          the pseudoproxy experiment: P-case (R=0.01) or N-case (R=4.00), both with the 490ppm truth
  member       the prior member: ${exp_members[P490]}
Options:
  -t, --tag TAG    append TAG to the case names instead of the default one (.mpost) to keep the existing cases
                   (keep TAG short: the FR case name must stay <= 107 characters, see config.zsh)
  -r, --recon FILE use this offline PDA reconstruction (default: recons/recon_Plio490ppm_R<R>_loc10000.nc,
                   with its monthly version recon_*_monthly.nc next to it)
  --tau DAYS       restoring timescale in days (default: ${tau_days})
  --no-salt        restore SST only (default: SST & SSS)
  --no-mpost       SR target = the annual posterior mean + the seasonal cycle of the free run
                   (default: the monthly offline PDA posterior of this member)
  -f, --force      delete the existing case & output directories of this run
  -n, --dry-run    only print the settings and run the checks
  --no-chain       (run_SR.zsh only) do not create & submit the FR run automatically after the SR run
EOF
}

# ==============================================
# parse_args "$@": sets exp, member, tag, recon, tau_days, salt, mpost, force, dry_run, chain
# ----------------------------------------------
parse_args() {
  recon='' salt=1 mpost=1 force=0 dry_run=0 chain=1
  local -a pos
  local tag_set=0
  tag=''
  while (( $# )); do
    case $1 in
      -t|--tag) tag=$2; tag_set=1; shift ;;
      -r|--recon) recon=$2; shift ;;
      --tau) tau_days=$2; shift ;;
      --no-salt) salt=0 ;;
      --no-mpost) mpost=0 ;;
      -f|--force) force=1 ;;
      -n|--dry-run) dry_run=1 ;;
      --no-chain) chain=0 ;;
      -h|--help) usage; exit 0 ;;
      -*) print_error ">>> Unknown option: $1"; usage; exit 1 ;;
      *) pos+=($1) ;;
    esac
    shift
  done
  if [[ ${tau_days} != <-> ]] || (( tau_days <= 0 )); then
    print_error ">>> --tau must be a positive integer number of days: ${tau_days}"; exit 1
  fi
  if (( ${#pos} != 2 )); then
    usage; exit 1
  fi
  (( mpost && ! tag_set )) && tag=.mpost
  set_exp ${pos[1]} ${pos[2]} "${tag}" "${recon}" || exit 1
}

# ==============================================
# run_python <args>: run python locally, or on ${target_host} if set (glob patterns must be single-quoted)
# ----------------------------------------------
run_python() {
  if [[ -n ${target_host} ]]; then
    print_hint ">>> Running on ${target_host}${target_jobid:+ (job ${target_jobid})}"
    PBS_JOBID=${target_jobid} ssh -o BatchMode=yes ${target_host} "cd ${PWD} && ${python} $*"
  else
    eval "${python} $*"
  fi
}

# ==============================================
# make_target <SR|FR> [TEMP|SALT]: create the restoring target of TEMP (default) or SALT if it does not exist yet
# ----------------------------------------------
make_target() {
  local phase=$1 vn=${2:-TEMP}
  local sr_tgt=${sr_target} fr_tgt=${fr_target} files=${free_ts}
  [[ ${vn} == SALT ]] && sr_tgt=${sr_target_salt} fr_tgt=${fr_target_salt} files=${free_ts_salt}
  if [[ ${phase} == SR ]]; then
    [[ -f ${sr_tgt} ]] && { print_success ">>> SR target (${vn}) exists: ${sr_tgt}"; return 0 }
    print_hint ">>> Creating the SR target (${vn}): ${sr_tgt}"
    local -a mpost_args
    (( mpost )) && mpost_args=(--recon-monthly ${recon_monthly_file} --member ${member})
    run_python ${scripts_dir}/make_restoring_target.py sr --var ${vn} \
      --files "'${files}'" --years ${free_years} --recon ${recon_file} ${mpost_args} --out ${sr_tgt}
  else
    [[ -f ${fr_tgt} ]] && { print_success ">>> FR target (${vn}) exists: ${fr_tgt}"; return 0 }
    print_hint ">>> Creating the FR target (${vn}): ${fr_tgt}"
    run_python ${scripts_dir}/make_restoring_target.py fr --var ${vn} \
      --files "'${eq_files}'" --years ${eq_years} --sr-target ${sr_tgt} --out ${fr_tgt}
  fi
}

# ==============================================
# make_mask <mask_file> [TEMP|SALT]: create the restoring mask of tau_days from the default one (tau = 20 days)
#   PT_RESTORE_RTAU (S_RESTORE_RTAU for SALT) is the inverse restoring timescale in 1/day
# ----------------------------------------------
make_mask() {
  local mask_file=$1 vn=${2:-TEMP}
  [[ -f ${mask_file} ]] && return 0
  print_hint ">>> Creating the ${vn} restoring mask (tau = ${tau_days} days): ${mask_file}"
  ${python} ${scripts_dir}/make_restoring_target.py mask --var ${vn} \
    --template ${scripts_dir}/restoring_mask_maxLev1_tau0.05_TEMP.nc --tau-days ${tau_days} --out ${mask_file}
}

# ==============================================
# run_case <SR|FR>: create, configure, build & submit the SR or FR case
# ----------------------------------------------
run_case() {
  local phase=$1
  local casename branch_case branch_date branch_root target target_salt nyrs
  if [[ ${phase} == SR ]]; then
    casename=${sr_case} branch_case=${free_case} branch_date=${free_date} branch_root=${rest_root}
    target=${sr_target} target_salt=${sr_target_salt} nyrs=${sr_nyrs}
  else
    # the SR run is archived to ${archive_root} by this workflow
    casename=${fr_case} branch_case=${sr_case} branch_date=${fr_date} branch_root=${archive_root}
    target=${fr_target} target_salt=${fr_target_salt} nyrs=${fr_nyrs}
  fi

  # ==============================================
  # Basic settings
  # ----------------------------------------------
  print_hint ">>> Basic settings (${phase} run of the ${exp}-case, member ${member})"
  local case_dir=${case_root}/${casename}
  local output_dir=${output_root}/${casename}
  local archive_dir=${archive_root}/${casename}
  local clone_dir=${case_root}/${branch_case}
  local branch_dir=${branch_root}/${branch_case}/rest/${branch_date}-00000
  local branch_link=${rest_link_root}/${branch_case}_${branch_date}
  local cam_rest_file=${branch_case}.cam.r.${branch_date}-00000.nc
  # CAM limits cam_branch_file to 256 characters, so a long branch case name (e.g., an SR case for its FR run) gets a hashed link name
  if (( ${#branch_link} + 1 + ${#cam_rest_file} > 256 )); then
    branch_link=${rest_link_root}/$(print -n ${branch_case} | md5sum | cut -c1-12)_${branch_date}
  fi
  local cam_branch_file=${branch_link}/${cam_rest_file}
  local mask_file=${scripts_dir}/restoring_mask_maxLev1_${tau_tag}_TEMP.nc
  local mask_file_salt=${scripts_dir}/restoring_mask_maxLev1_${tau_tag}_SALT.nc

  print_success ">>> casename: ${casename}"
  print_success ">>> case_dir: ${case_dir}"
  print_success ">>> output_dir: ${output_dir}"
  print_success ">>> archive_dir: ${archive_dir}"
  print_success ">>> branch from: ${branch_case} @ ${branch_date}"
  print_success ">>> branch_dir: ${branch_dir}"
  print_success ">>> restoring timescale: ${tau_days} days (${mask_file:t})"
  print_success ">>> restoring target: ${target}"
  if [[ ${phase} == SR ]] && (( mpost )); then
    print_success ">>>   = monthly offline PDA posterior of member ${member} (${recon_monthly_file})"
  elif [[ ${phase} == SR ]]; then
    print_success ">>>   = offline PDA posterior (${recon_file}) + seasonal cycle of the free run over years ${free_years[1]}-${free_years[2]}"
  else
    print_success ">>>   = SR target - TEMP climo of the SR run over years ${eq_years[1]}-${eq_years[2]}"
  fi
  if (( salt )); then
    print_success ">>> salinity restoring (${mask_file_salt:t}): ${target_salt}"
  fi
  [[ -n ${pop_dt_count} && ${phase} == SR ]] && print_success ">>> POP dt_count: ${pop_dt_count}"
  print_success ">>> run length: ${nyrs} years (${stop_n} years x $((nyrs / stop_n)) jobs)"
  # ==============================================

  # ==============================================
  # Checks
  # ----------------------------------------------
  print_hint '>>> Checks'
  local -a errors
  [[ -d ${clone_dir} ]] || errors+=("case to clone not found: ${clone_dir}")
  [[ -f ${branch_dir}/${branch_case}.cam.r.${branch_date}-00000.nc ]] || errors+=("restart files not found: ${branch_dir}")
  [[ -f ${mask_file} || -f ${scripts_dir}/restoring_mask_maxLev1_tau0.05_TEMP.nc ]] || errors+=("restoring mask not found: ${mask_file}")
  if [[ ${phase} == SR ]]; then
    [[ -f ${sr_target} || -f ${recon_file} ]] || errors+=("offline PDA reconstruction not found: ${recon_file}")
    (( mpost )) && [[ ! -f ${sr_target} && ! -f ${recon_monthly_file} ]] && errors+=("monthly offline PDA reconstruction not found: ${recon_monthly_file}")
  else
    [[ -f ${sr_target} ]] || errors+=("SR target not found: ${sr_target}")
    (( salt )) && [[ ! -f ${sr_target_salt} ]] && errors+=("SR target (SALT) not found: ${sr_target_salt}")
  fi
  local -a salt_files=(${~free_ts_salt}(N))
  (( salt )) && [[ ${phase} == SR && ! -f ${sr_target_salt} ]] && (( ! ${#salt_files} )) \
    && errors+=("SALT files of the free run not found: ${free_ts_salt}")
  if (( ! force )); then
    [[ -d ${case_dir} ]] && errors+=("case directory exists (use -f to delete it, or -t to use another case name): ${case_dir}")
    [[ -d ${output_dir} ]] && errors+=("output directory exists (use -f to delete it, or -t to use another case name): ${output_dir}")
  fi
  if (( ${#errors} )); then
    for e in ${errors}; do print_error ">>> ERROR: ${e}"; done
    return 1
  fi
  print_success '>>> All checks passed'
  if (( dry_run )); then
    print_warning '>>> Dry run: nothing is created'
    return 0
  fi
  # ==============================================

  make_mask ${mask_file}
  make_target ${phase}
  if (( salt )); then
    make_mask ${mask_file_salt} SALT
    make_target ${phase} SALT
  fi

  # ==============================================
  # Clean existing case and output directories
  # ----------------------------------------------
  if [[ -d ${case_dir} ]]; then
    print_warning ">>> Deleting the old case directory: ${case_dir}"
    rm -r ${case_dir}
  fi
  if [[ -d ${output_dir} ]]; then
    print_warning ">>> Deleting the old output directory: ${output_dir}"
    rm -r ${output_dir}
  fi
  mkdir -p ${rest_link_root}
  rm -f ${branch_link}
  ln -sf ${branch_dir} ${branch_link}
  # ==============================================

  # ==============================================
  # Create the case
  # ----------------------------------------------
  print_hint ">>> Creating the case"
  export PROJECT=${account}
  # (CIME 5 ignores $PRIORITY; the job priority is set with BATCH_COMMAND_FLAGS below)
  ${codebase}/cime/scripts/create_clone --case ${case_dir} --clone ${clone_dir} --cime-output-root ${output_root}
  cd ${case_dir}
  print_success ">>> cd to: ${case_dir}"
  # ==============================================

  # ==============================================
  # Define the run type
  # ----------------------------------------------
  print_hint ">>> Define the run type"
  ./xmlchange RUN_TYPE=branch
  ./xmlchange GET_REFCASE=TRUE
  ./xmlchange RUN_REFCASE=${branch_case}
  ./xmlchange RUN_REFDATE=${branch_date}
  ./xmlchange RUN_REFDIR=${branch_link}
  ./xmlchange CONTINUE_RUN=FALSE
  ./xmlchange OCN_TRACER_MODULES="iage wiso"
  ./xmlchange CLM_FORCE_COLDSTART=off
  ./xmlchange CLM_BLDNML_OPTS="-ignore_warnings" --append
  ./xmlchange CIME_OUTPUT_ROOT=${output_root}
  # an FR case is cloned from its SR case, so drop the SR -> FR hook
  ./xmlchange POSTRUN_SCRIPT=''
  rm -f chain.env chain.submitted
  # ==============================================

  # ==============================================
  # Configure the PE layout
  # ----------------------------------------------
  print_hint ">>> Configure the PE layout"
  local ntasks_atm=2816 ntasks_ocn=128 ntasks_lnd=896 ntasks_ice=1920 nthreads=1
  ./xmlchange NTASKS_CPL=${ntasks_atm},NTHRDS_CPL=${nthreads},ROOTPE_CPL=0
  ./xmlchange NTASKS_ATM=${ntasks_atm},NTHRDS_ATM=${nthreads},ROOTPE_ATM=0
  ./xmlchange NTASKS_LND=${ntasks_lnd},NTHRDS_LND=${nthreads},ROOTPE_LND=0
  ./xmlchange NTASKS_ICE=${ntasks_ice},NTHRDS_ICE=${nthreads},ROOTPE_ICE=${ntasks_lnd}
  ./xmlchange NTASKS_OCN=${ntasks_ocn},NTHRDS_OCN=${nthreads},ROOTPE_OCN=${ntasks_atm}
  ./xmlchange NTASKS_ROF=${ntasks_lnd},NTHRDS_ROF=${nthreads},ROOTPE_ROF=0
  # ==============================================

  # ==============================================
  # Add modules
  # ----------------------------------------------
  if [[ ${phase} == FR ]]; then
    print_hint '>>> Adding mods'
    cp ${scripts_dir}/forcing_pt_interior_fixed.F90 ${case_dir}/SourceMods/src.pop/forcing_pt_interior.F90
    (( salt )) && cp ${scripts_dir}/forcing_s_interior_fixed.F90 ${case_dir}/SourceMods/src.pop/forcing_s_interior.F90
  else
    rm -f ${case_dir}/SourceMods/src.pop/forcing_pt_interior.F90 ${case_dir}/SourceMods/src.pop/forcing_s_interior.F90
  fi
  # ==============================================

  # ==============================================
  # Setup
  # ----------------------------------------------
  print_hint '>>> Set up the case'
  ./case.setup --reset
  # ==============================================

  # ==============================================
  # Configure & preview the namelists
  # ----------------------------------------------
  print_hint '>>> Configure & preview the namelists'
  cat << EOF >> user_nl_cam
cam_branch_file	= '${cam_branch_file}'
EOF

  cat << EOF >> user_nl_pop
! namelists for restoring (${phase})
pt_interior_data_type='monthly'
pt_interior_filename='${target}'
pt_interior_file_fmt='nc'
pt_interior_variable_restore=.true.
pt_interior_restore_filename='${mask_file}'
pt_interior_restore_file_fmt='nc'

ltavg_ignore_extra_streams = .true.
pt_interior_surface_restore = .true.
EOF

  if (( salt )); then
    cat << EOF >> user_nl_pop
! namelists for salinity restoring (${phase})
s_interior_data_type='monthly'
s_interior_filename='${target_salt}'
s_interior_file_fmt='nc'
s_interior_variable_restore=.true.
s_interior_restore_filename='${mask_file_salt}'
s_interior_restore_file_fmt='nc'
s_interior_data_renorm = 0.001   ! the targets are in psu (g/kg); the model unit is g/g
s_interior_surface_restore = .true.
EOF
  fi

  # the FR case inherits dt_count from the user_nl_pop of its SR case (cloned)
  if [[ -n ${pop_dt_count} ]] && ! grep -q '^ *dt_count' user_nl_pop; then
    echo "dt_count = ${pop_dt_count}" >> user_nl_pop
  fi

  ./preview_namelists
  # ==============================================

  # ==============================================
  # Build
  # ----------------------------------------------
  print_hint '>>> Build the case'
  ./case.build
  # ==============================================

  # ==============================================
  # Configure the job
  # ----------------------------------------------
  print_hint '>>> Configure the job'
  ./xmlchange STOP_OPTION=nyears
  ./xmlchange STOP_N=${stop_n}
  ./xmlchange REST_N=${stop_n}
  ./xmlchange RESUBMIT=$((nyrs / stop_n - 1))
  ./xmlchange JOB_QUEUE=main
  ./xmlchange JOB_WALLCLOCK_TIME=12:00:00
  ./xmlchange DOUT_S=TRUE
  ./xmlchange DOUT_S_ROOT=${archive_dir}
  ./xmlchange PROJECT=${account}
  ./xmlchange BATCH_COMMAND_FLAGS="-q main -l walltime=12:00:00 -l job_priority=${priority} -A ${account}" --subgroup case.run
  ./xmlchange BATCH_COMMAND_FLAGS="-q main -l walltime=0:20:00 -l job_priority=premium -A ${account}" --subgroup case.st_archive
  # ==============================================

  # ==============================================
  # Hook the post-run steps to the end of the run:
  #   SR: timeseries (gen_ts.pbs) + FR target & FR case (sr2fr.pbs, unless --no-chain)
  #   FR: timeseries (gen_ts.pbs)
  # ----------------------------------------------
  local run_years=(${sr_years})
  [[ ${phase} == FR ]] && run_years=(${fr_years})
  local do_sr2fr=0
  [[ ${phase} == SR ]] && (( chain )) && do_sr2fr=1
  if (( gen_ts || do_sr2fr )); then
    print_hint '>>> Hook the post-run steps to the end of the run'
    cat >! chain.env << EOF
SCRIPTS_DIR=${scripts_dir}
PHASE=${phase}
EXP=${exp}
MEMBER=${member}
TAG=${tag}
RECON=${recon_file}
TAU_DAYS=${tau_days}
SALT=${salt}
MPOST=${mpost}
POP_DT_COUNT=${pop_dt_count}
ACCOUNT=${account}
PRIORITY=${priority}
PYTHON=${python}
SR2FR=${do_sr2fr}
CHAIN_QUEUE=${chain_queue}
CHAIN_SELECT=${chain_select}
CHAIN_WALLTIME=${chain_walltime}
GEN_TS=${gen_ts}
GEN_TS_COMP_GROUPS=(${(j: :)${(@qq)gen_ts_comp_groups}})
GEN_TS_WALLTIMES=(${gen_ts_walltimes})
GEN_TS_QUEUE=${gen_ts_queue}
GEN_TS_SELECT=${gen_ts_select}
GEN_TS_PRIORITY=${gen_ts_priority}
HIST_DIR=${archive_dir}
TS_DIR=${ts_root}/${casename}
TS_STAGING=${ts_staging_root}/${casename}
TS_STAGING_ROOT=${ts_staging_root}
TS_YEARS=(${run_years})
TS_NYRS=${ts_nyrs}
EOF
    ./xmlchange POSTRUN_SCRIPT=${scripts_dir}/postrun_chain.zsh
    (( gen_ts )) && print_success ">>> After the last segment is archived, gen_ts.pbs will write the timeseries of years ${run_years[1]}-${run_years[2]} to ${ts_root}/${casename}"
    (( do_sr2fr )) && print_success ">>> After the last segment is archived, sr2fr.pbs will create the FR target and the FR case"
  fi
  # ==============================================
  # Submit
  # ----------------------------------------------
  print_hint '>>> Submit the job'
  ./case.submit
  print_success '>>> Job submitted'
  # ==============================================
}
