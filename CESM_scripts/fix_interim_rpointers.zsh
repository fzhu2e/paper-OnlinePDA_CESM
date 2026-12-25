#!/bin/zsh
# ==============================================
# Make the interim restart sets of a case (DOUT_S_SAVE_INTERIM_RESTART_FILES=TRUE) usable as branch points.
#
# For an interim restart date, st_archive (CIME 5) writes the POP rpointer from the template 'rpointer.ocn.*' of
# env_archive.xml literally, i.e., to a file named 'rpointer.ocn.*' without the RESTART_FMT line, and writes no
# rpointer.ocn.ovf; POP (buildnml & the overflow module) needs both. This script writes them, as in the restart set
# of the last date of a job:
#   rpointer.ocn.restart: ./<case>.pop.r.<date>.nc + RESTART_FMT=nc
#   rpointer.ocn.ovf:     ./<case>.pop.ro.<date>
# Restart sets that already have rpointer.ocn.restart are left untouched.
#
# Usage: fix_interim_rpointers.zsh <archive_dir>   (the DOUT_S_ROOT of the case, with rest/<date>/)
# ==============================================
archive_dir=${1:?usage: fix_interim_rpointers.zsh <archive_dir>}
setopt nullglob

for r in ${archive_dir}/rest/*-00000(/); do
  [[ -f ${r}/rpointer.ocn.restart ]] && continue
  date=${r:t}
  pop_r=(${r}/*.pop.r.${date}.nc)
  pop_ro=(${r}/*.pop.ro.${date})
  if (( ${#pop_r} != 1 || ${#pop_ro} != 1 )); then
    echo ">>> fix_interim_rpointers: ${r}: no unique pop.r/pop.ro; skipped"
    continue
  fi
  chmod u+w ${r}
  printf './%s\nRESTART_FMT=nc\n' ${pop_r[1]:t} >! ${r}/rpointer.ocn.restart
  printf './%s\n' ${pop_ro[1]:t} >! ${r}/rpointer.ocn.ovf
  rm -f "${r}/rpointer.ocn.*"
  echo ">>> fix_interim_rpointers: ${r}: wrote rpointer.ocn.restart & rpointer.ocn.ovf"
done
exit 0
