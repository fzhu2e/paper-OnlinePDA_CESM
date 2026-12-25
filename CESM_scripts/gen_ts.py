#!/usr/bin/env python
'''Generate timeseries files from the archived history files of a case with x4c (needs NCO and mpi4py).

The output follows the layout of the existing timeseries: <ts_dir>/<comp>/proc/tseries/<hstr>/<case>.<hstr>.<var>.<YYYYMM-YYYYMM>.nc

Example:
    python gen_ts.py --hist-dir <archive_root>/<case> --ts-dir <ts_root>/<case> \\
        --staging-dir <scratch>/<case> --years 781 880 --comps ocn --nproc 128
'''
import argparse
import time

import x4c

# history streams that are not converted (daily ocean output, once-only files)
AVOID_LIST = ['nday1']


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--hist-dir', required=True, help='archive directory of the case (contains atm/hist, ocn/hist, ...)')
    p.add_argument('--ts-dir', required=True, help='output timeseries directory of the case')
    p.add_argument('--staging-dir', default=None, help='scratch directory for the intermediate files')
    p.add_argument('--years', nargs=2, type=int, required=True, metavar=('SYR', 'EYR'))
    p.add_argument('--timestep', type=int, default=50, help='years per timeseries file')
    p.add_argument('--comps', nargs='+', default=['atm', 'ocn', 'lnd', 'ice', 'rof'])
    p.add_argument('--nproc', type=int, default=128)
    p.add_argument('--no-overwrite', action='store_true')
    args = p.parse_args()

    start = time.time()
    case = x4c.History(args.hist_dir, comps=args.comps, avoid_list=AVOID_LIST)
    case.gen_ts(
        output_dirpath=args.ts_dir,
        staging_dirpath=args.staging_dir,
        comps=args.comps,
        timespan=tuple(args.years),
        timestep=args.timestep,
        timestep_unit='year',
        nproc=args.nproc,
        overwrite=not args.no_overwrite,
    )
    print(f'>>> Elapsed wall-clock time: {(time.time()-start)/60:.1f} mins')


if __name__ == '__main__':
    main()
