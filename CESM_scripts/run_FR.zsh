#!/bin/zsh
# ==============================================
# Phase (iii) of the online PDA: the fixed-tendency restoring (FR) run of one prior member.
#   1. create the FR targets (SR targets - TEMP & SALT climo of the late SR run) if they do not exist
#   2. create, build & submit the FR case with forcing_{pt,s}_interior_fixed.F90, branching from the end of the SR run
#
# Normally called by sr2fr.pbs at the end of the SR run; can also be run by hand on a finished SR run.
#
# Usage: run_FR.zsh [-t TAG] [-r RECON] [--tau DAYS] [--no-salt] [--no-mpost] [-f] [-n] <P|N> <member>
# Example: run_FR.zsh -n P 350ppm
# ==============================================
set -e
scripts_dir=${0:A:h}
source ${scripts_dir}/lib.zsh

parse_args "$@"
run_case FR
