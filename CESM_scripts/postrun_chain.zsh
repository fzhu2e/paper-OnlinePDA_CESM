#!/bin/zsh
# ==============================================
# CIME POSTRUN_SCRIPT of the SR & FR cases (set by run_SR.zsh/run_FR.zsh), called by case.run as
# `postrun_chain.zsh <caseroot>` at the end of every run segment (log: $RUNDIR/postrun.external.log.*).
#
# On the last segment (RESUBMIT == 0), submit with a dependency on this segment's st_archive job,
# so that they start only after the history & restart files are archived:
#   - gen_ts.pbs, one job per group of components (if GEN_TS=1 in chain.env)
#   - sr2fr.pbs (SR case only, if SR2FR=1 in chain.env)
#
# NOTE: this script must never fail; otherwise case.run is marked failed and st_archive is cancelled.
# ==============================================
caseroot=$1
cd ${caseroot} || exit 0

if [[ ! -f chain.env ]]; then
  echo ">>> postrun_chain: no chain.env in ${caseroot}; nothing to do"
  exit 0
fi
source ./chain.env

resubmit=$(./xmlquery --value RESUBMIT)
if (( resubmit > 0 )); then
  echo ">>> postrun_chain: RESUBMIT=${resubmit}; not the last segment"
  exit 0
fi

if [[ -f chain.submitted ]]; then
  echo ">>> postrun_chain: already submitted ($(<chain.submitted)); remove chain.submitted to resubmit"
  exit 0
fi

# CaseStatus: "... case.submit success case.run:9698258.desched1, case.st_archive:9698259.desched1"
st_archive_id=$(grep "case.submit success" CaseStatus | tail -1 | grep -o "case.st_archive:[^ ,]*" | cut -d: -f2)
if [[ -z ${st_archive_id} ]]; then
  echo ">>> postrun_chain: cannot find the st_archive job id in CaseStatus; submit the post-run jobs by hand (see gen_ts.pbs and sr2fr.pbs)"
  exit 0
fi

jobids=()
if (( GEN_TS )); then
  for i in {1..${#GEN_TS_COMP_GROUPS}}; do
    comps=${GEN_TS_COMP_GROUPS[i]}
    jobid=$(qsub -A ${ACCOUNT} -q ${GEN_TS_QUEUE} -l ${GEN_TS_SELECT} -l walltime=${GEN_TS_WALLTIMES[i]:-04:00:00} -l job_priority=${GEN_TS_PRIORITY:-premium} \
      -N gts_${PHASE}_${comps// /} -W depend=afterok:${st_archive_id} \
      -o ${caseroot}/chain.gen_ts_${comps// /}.log -j oe \
      -v CHAIN_ENV=${caseroot}/chain.env,COMPS="${comps}" \
      ${SCRIPTS_DIR}/gen_ts.pbs)
    echo ">>> postrun_chain: gen_ts.pbs (${comps}): ${jobid:-qsub failed}"
    jobids+=(${jobid})
  done
fi

if (( SR2FR )); then
  jobid=$(qsub -A ${ACCOUNT} -q ${CHAIN_QUEUE} -l ${CHAIN_SELECT} -l walltime=${CHAIN_WALLTIME} \
    -W depend=afterok:${st_archive_id} \
    -o ${caseroot}/chain.sr2fr.log -j oe \
    -v CHAIN_ENV=${caseroot}/chain.env \
    ${SCRIPTS_DIR}/sr2fr.pbs)
  echo ">>> postrun_chain: sr2fr.pbs: ${jobid:-qsub failed}"
  jobids+=(${jobid})
fi

echo "${jobids} (after st_archive ${st_archive_id})" >! chain.submitted
exit 0
