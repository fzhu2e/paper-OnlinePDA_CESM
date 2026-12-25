#!/usr/bin/env python
'''Create the POP restoring target files for the two-phase online PDA.

  sr: target for the standard restoring (SR) run
        TEMPERATUREmm = monthly climo of [TEMP_free - mean(TEMP_free)] + offline PDA posterior mean
      i.e., the offline PDA annual-mean SST target with the free run's seasonal cycle superimposed
      With --recon-monthly & --member (the default of run_SR.zsh):
        TEMPERATUREmm = the offline PDA monthly posterior of this member (recons/recon_*_monthly.nc) at the restored levels
      i.e., the member's own posterior seasonal cycle, which stays near freezing in winter under the sea ice
      (the free run's seasonal cycle of a cold member is flat there, so the default target is too warm in winter)

  fr: target for the fixed-tendency restoring (FR) run, read by forcing_pt_interior_fixed.F90
        TEMPERATURE_diffmm = TEMPERATUREmm (SR target) - monthly climo of TEMP from the SR run (x_eq)

  mask: restoring mask with a uniform restoring timescale, from a template mask (same PT_RESTORE_MAX_LEVEL)
        PT_RESTORE_RTAU = 1 / tau_days (1/day)

With --var SALT, the same targets are made for salinity (s_interior restoring): SALINITYmm (sr), SALINITY_diffmm (fr,
read by forcing_s_interior_fixed.F90), and S_RESTORE_RTAU/S_RESTORE_MAX_LEVEL (mask). The salinity targets are in
g/kg (psu), as in the POP output and the recon files; POP needs s_interior_data_renorm = 0.001 to convert them to g/g.

TEMP (SALT) is read from monthly POP output, either timeseries files (*.pop.h.TEMP.YYYYMM-YYYYMM.nc)
or history files (*.pop.h.YYYY-MM.nc, e.g., the short-term archive of a run), selected by --years.

Examples:
    python make_restoring_target.py sr \\
        --files '<ts_dir>/ocn/proc/tseries/month_1/*.pop.h.TEMP.*.nc' --years 731 780 \\
        --recon ../recons/recon_Plio400ppm_R0.01_loc10000.nc --out <target_dir>/SR_target.nc

    python make_restoring_target.py fr \\
        --files '<archive>/<SR_case>/ocn/hist/*.pop.h.????-??.nc' --years 831 880 \\
        --sr-target <target_dir>/SR_target.nc --out <target_dir>/FR_target.nc
'''
import argparse
import datetime
import glob
import os
import re

import numpy as np
import xarray as xr

# the name of the restoring target fields read by POP (forcing_pt_interior.F90 & forcing_s_interior.F90)
FIELD_NAMES = {'TEMP': 'TEMPERATURE', 'SALT': 'SALINITY'}

# timeseries: <case>.pop.h.TEMP.078101-083012.nc; history: <case>.pop.h.0781-01.nc
TS_PATTERN = re.compile(r'\.(\d{4})\d{2}-(\d{4})\d{2}\.nc$')
HIST_PATTERN = re.compile(r'\.(\d{4})-\d{2}\.nc$')


def select_files(patterns, years):
    '''Expand the glob patterns and keep the files that overlap with the years.'''
    paths = sorted({p for pattern in patterns for p in glob.glob(pattern)})
    selected = []
    for path in paths:
        if m := TS_PATTERN.search(path):
            syr, eyr = int(m.group(1)), int(m.group(2))
        elif m := HIST_PATTERN.search(path):
            syr = eyr = int(m.group(1))
        else:
            continue
        if syr <= years[1] and eyr >= years[0]:
            selected.append(path)

    if len(selected) == 0:
        raise FileNotFoundError(f'No monthly POP files found for years {years} in: {patterns}')
    return selected


def load_monthly(patterns, years, vn='TEMP'):
    '''Load monthly TEMP (or SALT) within the years (inclusive) and check that no month is missing.'''
    paths = select_files(patterns, years)
    print(f'>>> Loading {vn} from {len(paths)} files: {os.path.basename(paths[0])} ... {os.path.basename(paths[-1])}')
    ds = xr.open_mfdataset(
        paths, preprocess=lambda ds: ds[[vn]], chunks={'time': 12},
        combine='nested', concat_dim='time',
        data_vars='minimal', coords='minimal', compat='override',
        decode_times=xr.coders.CFDatetimeCoder(use_cftime=True), decode_timedelta=False,
        parallel=True,
    )
    da = ds[vn]
    # CESM1 stamps monthly means at the end of the month (e.g., Jan -> 02-01 00:00), shift back as x4c does
    da['time'] = [(t - datetime.timedelta(days=15)).replace(day=1) for t in da['time'].values]
    da = da.sel(time=(da['time.year'] >= years[0]) & (da['time.year'] <= years[1]))

    nyrs = years[1] - years[0] + 1
    if da.sizes['time'] != nyrs * 12:
        raise ValueError(f'Expected {nyrs*12} months for years {years}, got {da.sizes["time"]}')
    return da


def to_pop_fields(da_climo, prefix):
    '''Convert a monthly climo (time=1..12, z_t, nlat, nlon) to the 12 fields read by POP.'''
    ds_out = xr.Dataset()
    for i in range(1, 13):
        da_tmp = da_climo.sel(time=i).rename({'z_t': 'depth', 'nlon': 'X', 'nlat': 'Y'})
        da_tmp = da_tmp.drop_vars(['ULAT', 'ULONG'], errors='ignore')
        da_tmp.attrs.clear()
        ds_out[f'{prefix}{i:02d}'] = da_tmp
    return ds_out


def monthly_climo(da):
    return da.groupby('time.month').mean('time').rename({'month': 'time'})


def make_sr(args):
    # every month has the same number of years, so climo(x - mean(x)) = climo(x) - mean(climo(x)),
    # which needs a single pass over the data
    da_prior_climo = monthly_climo(load_monthly(args.files, args.years, args.var)).compute()
    da_prior_mean = da_prior_climo.mean('time')
    da_prior_anom_climo = da_prior_climo - da_prior_mean

    if args.recon_monthly:
        # the member's monthly posterior (time=1..12) at the levels of the recon file; below them, the free run's climo
        da_recon = xr.open_dataset(args.recon_monthly)[args.var].sel(ens=args.member)
        da_recon = da_recon.drop_vars(['TLAT', 'TLONG', 'ULAT', 'ULONG', 'ens'], errors='ignore').transpose('time', 'z_t', 'nlat', 'nlon')
        assert list(da_recon['time'].values) == list(range(1, 13)), da_recon['time'].values
        print(f'>>> Monthly posterior of member {args.member} at z_t = {da_recon["z_t"].values}; the levels below are taken from the free run')
        deep = da_prior_climo['z_t'] > da_recon['z_t'].max()
        da_recon = da_recon.reindex(z_t=da_prior_climo['z_t'], method='nearest', tolerance=1.0)
        da_target = xr.where(deep, da_prior_climo.drop_vars(['TLAT', 'TLONG'], errors='ignore'), da_recon)
        return to_pop_fields(da_target, FIELD_NAMES[args.var])

    da_recon = xr.open_dataset(args.recon)[args.var].isel(time=0).mean('ens')
    nlev = da_recon.sizes['z_t']
    if nlev < da_prior_climo.sizes['z_t']:
        # The shrunk recon files in this repo keep only the surface level, which is the only level restored
        # (maxLev=1 in the restoring mask). Below it, the target falls back to the free run, i.e., no DA increment.
        print(f'>>> The recon has {nlev} level(s); the levels below are taken from the free run')
        deep = da_prior_climo['z_t'] > da_recon['z_t'].max()
        da_recon = da_recon.reindex(z_t=da_prior_climo['z_t'], method='nearest', tolerance=1.0)
        da_recon = da_recon.where(~deep, da_prior_mean)

    da_target = da_prior_anom_climo + da_recon.drop_vars(['time', 'ens'], errors='ignore')
    return to_pop_fields(da_target, FIELD_NAMES[args.var])


def make_fr(args):
    ds_target = xr.open_dataset(args.sr_target)
    name = FIELD_NAMES[args.var]
    da_eq_climo = monthly_climo(load_monthly(args.files, args.years, args.var))
    ds_eq = to_pop_fields(da_eq_climo, name)

    ds_out = xr.Dataset()
    for i in range(1, 13):
        da_diff = ds_target[f'{name}{i:02d}'] - ds_eq[f'{name}{i:02d}']
        da_diff.attrs.clear()
        ds_out[f'{name}_diff{i:02d}'] = da_diff
    return ds_out


def make_mask(args):
    ds = xr.open_dataset(args.template)
    ds['PT_RESTORE_RTAU'] = xr.where(np.isfinite(ds['PT_RESTORE_RTAU']), 1 / args.tau_days, ds['PT_RESTORE_RTAU'])
    if args.var == 'SALT':
        # forcing_s_interior.F90 reads S_RESTORE_MAX_LEVEL & S_RESTORE_RTAU
        ds = ds.rename({'PT_RESTORE_MAX_LEVEL': 'S_RESTORE_MAX_LEVEL', 'PT_RESTORE_RTAU': 'S_RESTORE_RTAU'})
    return ds


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest='phase', required=True)

    for phase in ['sr', 'fr']:
        s = sub.add_parser(phase)
        s.add_argument('--files', nargs='+', required=True, help='glob pattern(s) of monthly POP files with TEMP (SALT)')
        s.add_argument('--years', nargs=2, type=int, required=True, metavar=('SYR', 'EYR'),
                       help='model years (inclusive) used for the climo')
        s.add_argument('--out', required=True, help='output file (pt_interior_filename)')
        s.add_argument('--overwrite', action='store_true')

    sub.choices['sr'].add_argument('--recon', required=True, help='offline PDA reconstruction file (recons/recon_*.nc)')
    sub.choices['sr'].add_argument('--recon-monthly', help='monthly offline PDA reconstruction (recons/recon_*_monthly.nc): '
                                   'use the monthly posterior of --member as the target instead of --recon + the free run seasonal cycle')
    sub.choices['sr'].add_argument('--member', help='the prior member (ens) of --recon-monthly')
    sub.choices['fr'].add_argument('--sr-target', required=True, help='restoring target used by the SR run')

    s = sub.add_parser('mask')
    s.add_argument('--template', required=True, help='restoring mask to copy (PT_RESTORE_MAX_LEVEL & the grid)')
    s.add_argument('--tau-days', type=float, required=True, help='restoring timescale in days')
    s.add_argument('--out', required=True, help='output file (pt_interior_restore_filename)')
    s.add_argument('--overwrite', action='store_true')

    for sp in sub.choices.values():
        sp.add_argument('--var', choices=list(FIELD_NAMES), default='TEMP', help='the restored variable (default: TEMP)')
    args = p.parse_args()
    if args.phase == 'sr' and bool(args.recon_monthly) != bool(args.member):
        p.error('--recon-monthly and --member go together')

    if os.path.exists(args.out) and not args.overwrite:
        raise FileExistsError(f'{args.out} exists; pass --overwrite to replace it')

    ds_out = {'sr': make_sr, 'fr': make_fr, 'mask': make_mask}[args.phase](args)
    detail = f'tau {args.tau_days:g} days' if args.phase == 'mask' else f'years {args.years[0]}-{args.years[1]}'
    detail = f'{args.var}, {detail}'
    ds_out.attrs['history'] = f'{datetime.datetime.now():%Y-%m-%d %H:%M:%S}: make_restoring_target.py {args.phase}, {detail}'

    # write to a temp file first so that a half-written target is never picked up by a run
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    tmp = f'{args.out}.tmp'
    ds_out.to_netcdf(tmp)
    os.replace(tmp, args.out)
    print(f'>>> Saved: {args.out}')


if __name__ == '__main__':
    main()
