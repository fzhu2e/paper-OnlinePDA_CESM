#!/bin/zsh
# ==============================================
# Phase (ii) of the online PDA: the standard restoring (SR) run of one prior member.
#   1. create the SR targets (SST & SSS of the monthly offline PDA posterior of the member) if they do not exist
#   2. create, build & submit the SR case, branching from the free run
#   3. unless --no-chain, hook postrun_chain.zsh so that the FR run (run_FR.zsh) is created & submitted
#      automatically once the last SR segment is archived
#
# Usage: run_SR.zsh [-t TAG] [-r RECON] [--tau DAYS] [--no-salt] [--no-mpost] [-f] [-n] [--no-chain] <P|N> <member>
# Example: run_SR.zsh -n P 350ppm
# ==============================================
set -e
scripts_dir=${0:A:h}
source ${scripts_dir}/lib.zsh

parse_args "$@"
run_case SR
