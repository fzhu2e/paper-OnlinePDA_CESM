#!/bin/zsh
# ==============================================
# Run the two-phase online PDA (SR -> FR) for the prior members of the P- or N-case.
# Each member gets an SR run (run_SR.zsh); at its end, the FR target and the FR run are created
# and submitted automatically (postrun_chain.zsh -> sr2fr.pbs -> run_FR.zsh).
#
# Usage: run_online_DA.zsh [-t TAG] [-r RECON] [--tau DAYS] [--no-salt] [--no-mpost] [--no-chain] [-f] [-n] <P|N> [member ...]
#   members default to all four prior members of the experiment
# Examples:
#   run_online_DA.zsh -n P            # check the settings of the P-case runs
#   run_online_DA.zsh N 350ppm        # N-case, 350ppm member only
#   run_online_DA.zsh --tau 5 --no-chain P 1xCO2
#                                     # SR run only, with tau = 5 days
# ==============================================
set -e
scripts_dir=${0:A:h}
source ${scripts_dir}/print_colors.zsh
source ${scripts_dir}/config.zsh

opts=() pos=()
while (( $# )); do
  case $1 in
    -t|--tag|-r|--recon|--tau) opts+=($1 $2); shift ;;
    -f|--force|-n|--dry-run|--no-chain|--no-salt|--no-mpost) opts+=($1) ;;
    -h|--help) sed -n '2,12p' ${0:A}; exit 0 ;;
    -*) print_error ">>> Unknown option: $1"; exit 1 ;;
    *) pos+=($1) ;;
  esac
  shift
done
exp=${pos[1]}
[[ -n ${exp} && -n ${exp_alias[$exp]} ]] && exp=${exp_alias[$exp]}
if (( ${#pos} < 1 )) || [[ -z ${exp_members[$exp]} ]]; then
  sed -n '2,12p' ${0:A}; exit 1
fi
members=(${pos[2,-1]})
(( ${#members} )) || members=(${=exp_members[$exp]})

failed=()
for member in ${members}; do
  print_hint "======== ${exp}-case, member ${member} ========"
  zsh ${scripts_dir}/run_SR.zsh ${opts} ${exp} ${member} || failed+=(${member})
done

if (( ${#failed} )); then
  print_error ">>> Failed members: ${failed}"
  exit 1
fi
print_success ">>> Done: ${members}"
