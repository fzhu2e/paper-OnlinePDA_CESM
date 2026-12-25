#!/usr/bin/env python
'''Internal variability of 50-year means, for the significance of the bias maps (Figs. 3, 4, 7, 8).

For each variable, the annual means of the quasi-equilibrated free runs are linearly detrended per run segment, and
the standard deviation of a 50-year mean (sigma50) is estimated at each grid point in two ways:

  block: pooled non-overlapping 50-year block means of the detrended anomalies;
         each segment with K blocks contributes K-2 degrees of freedom (mean and trend removed)
  ar1:   pooled AR(1) fit to the detrended annual anomalies,
         sigma50^2 = sigma1^2 / 50 * [1 + 2 sum_{k=1}^{49} (1 - k/50) r1^k]

ar1 is also computed for the Truth runs alone (400ppm for the P-case, 490ppm for the N-case).
The output sims/sigma50_{vn}.nc is on the native grid of sims/da_{vn}_*.nc (same coords and attrs),
so `xr.open_dataset(...)[name].x.regrid()` works as for the other fields.

Usage: python calc_sigma50.py [vn ...]   (default: SST LST PRECT SSS aice PSL PS)
'''
import glob
import os
import re
import sys
import time

import numpy as np
import xarray as xr

ts_ppc = '/glade/campaign/cgd/ppc/fengzhu/CESM_output/timeseries'
ts_uazn = '/glade/campaign/univ/uazn0034/fengzhu/CESM_output/timeseries'
prefix = 'b.e13.B1850C5CN.ne30_g16.icesm131_ihesp'
sims_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../sims')

# free-run segments (inclusive years, multiples of 50 years); 1xCO2 has no output for 701-800
runs = {
    '1xCO2':  (f'{ts_ppc}/b.e13.B1850C5CN.ne30_g16.icesm13_ihesp.midPliocene.1x.001', [(401, 700), (801, 1000)]),
    '2xCO2':  (f'{ts_ppc}/b.e13.B1850C5CN.ne30_g16.icesm13_ihesp.midPliocene.2x.001', [(151, 450)]),
    '350ppm': (f'{ts_uazn}/{prefix}.pW.Plio_350ppm', [(431, 780)]),
    '400ppm': (f'{ts_uazn}/{prefix}.pW.Plio_400ppm', [(451, 800)]),
    '490ppm': (f'{ts_uazn}/{prefix}.pW.Plio_490ppm', [(421, 520)]),
}
truth_runs = ['400ppm', '490ppm']

# vn: (comp, hstr, raw variables summed, top level only)
vn_info = {
    'SST':   ('ocn', 'pop.h',  ['TEMP'],           True),
    'SSS':   ('ocn', 'pop.h',  ['SALT'],           True),
    'LST':   ('atm', 'cam.h0', ['TS'],             False),  # land mask applied by the bias maps
    'PRECT': ('atm', 'cam.h0', ['PRECC', 'PRECL'], False),
    'PSL':   ('atm', 'cam.h0', ['PSL'],            False),
    'PS':    ('atm', 'cam.h0', ['PS'],             False),
    'aice':  ('ice', 'cice.h', ['aice'],           False),
}

NB = 50  # years per block
DPM = np.array([31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]) / 365  # noleap month weights
SPAN = re.compile(r'\.(\d{4})\d{2}-(\d{4})\d{2}\.nc$')


def annual_means(run_dir, comp, hstr, raw_vns, top, years):
    '''Annual means (n_years, *space) of the sum of raw_vns within years (inclusive).'''
    total = None
    for vn in raw_vns:
        paths = sorted(glob.glob(f'{run_dir}/{comp}/proc/tseries/*/*.{hstr}.{vn}.*.nc'))
        chunks = []
        for path in paths:
            syr, eyr = map(int, SPAN.search(path).groups())
            if eyr < years[0] or syr > years[1]:
                continue
            with xr.open_dataset(path, decode_times=False) as ds:
                da = ds[vn]
                if top:
                    da = da.isel(z_t=0)
                x = da.values.astype(np.float64)
            nyr = eyr - syr + 1
            if x.shape[0] != nyr * 12:
                raise ValueError(f'{path}: {x.shape[0]} months for {nyr} years')
            x = np.tensordot(DPM, x.reshape(nyr, 12, *x.shape[1:]), axes=([0], [1]))
            yrs = np.arange(syr, eyr + 1)
            chunks.append(x[(yrs >= years[0]) & (yrs <= years[1])])
        x = np.concatenate(chunks)
        if x.shape[0] != years[1] - years[0] + 1:
            raise ValueError(f'{run_dir} {vn}: {x.shape[0]} years found for {years}')
        total = x if total is None else total + x
    return total


def ar1_sigma50(sum_e2, sum_lag, dof):
    sigma1_2 = sum_e2 / dof
    with np.errstate(invalid='ignore', divide='ignore'):
        r1 = np.clip(sum_lag / sum_e2, -0.99, 0.99)
    k = np.arange(1, NB)
    factor = 1 + 2 * np.sum((1 - k / NB)[:, None] * r1.reshape(1, -1) ** k[:, None], axis=0).reshape(r1.shape)
    return np.sqrt(sigma1_2 / NB * factor), r1


def calc(vn):
    comp, hstr, raw_vns, top = vn_info[vn]
    acc = {'blk2': 0, 'blk_dof': 0, 'e2': 0, 'lag': 0, 'ann_dof': 0}
    per_run = {}
    for run, (run_dir, segments) in runs.items():
        r = {'e2': 0, 'lag': 0, 'ann_dof': 0}
        for years in segments:
            t0 = time.time()
            x = annual_means(run_dir, comp, hstr, raw_vns, top, years)
            n = x.shape[0]
            t = np.arange(n) - (n - 1) / 2
            tt = t.reshape(-1, *[1] * (x.ndim - 1))
            e = x - x.mean(0) - tt * (np.sum(tt * x, axis=0) / np.sum(t**2))

            K = n // NB
            if K >= 3:  # 2 dof are taken by the mean and the trend
                blk = e[:K * NB].reshape(K, NB, *e.shape[1:]).mean(1)
                acc['blk2'] = acc['blk2'] + np.sum(blk**2, axis=0)
                acc['blk_dof'] += K - 2
            for d in (acc, r):
                d['e2'] = d['e2'] + np.sum(e**2, axis=0)
                d['lag'] = d['lag'] + np.sum(e[1:] * e[:-1], axis=0)
                d['ann_dof'] += n - 2
            print(f'>>> {vn} {run} {years}: {n} yrs, {K} blocks ({time.time() - t0:.0f} s)', flush=True)
        per_run[run] = r

    out = {
        'block': np.sqrt(acc['blk2'] / acc['blk_dof']),
        'ar1': ar1_sigma50(acc['e2'], acc['lag'], acc['ann_dof'])[0],
    }
    out['r1'] = ar1_sigma50(acc['e2'], acc['lag'], acc['ann_dof'])[1]
    for run in truth_runs:
        out[f'ar1_{run}'] = ar1_sigma50(per_run[run]['e2'], per_run[run]['lag'], per_run[run]['ann_dof'])[0]
    print(f'>>> {vn}: block dof = {acc["blk_dof"]}, annual dof = {acc["ann_dof"]}', flush=True)

    # same native grid, coords, and attrs as the fields plotted in the figures
    template = f'{sims_dir}/da_{vn}_400ppm.nc'
    if not os.path.exists(template):  # the variables added later (e.g., PS) only have the updated 400ppm prior
        template = f'{sims_dir}/da_{vn}_400ppm.nc'
    template = xr.open_dataarray(template).isel(time=0, drop=True).load()
    ds_out = xr.Dataset()
    # keep only the attrs used by x4c to regrid (plain str, as vlen string attrs can crash netCDF4 on reading)
    attrs = {k: str(template.attrs[k]) for k in ['comp', 'grid', 'units'] if k in template.attrs}
    for name, val in out.items():
        da = template.copy(data=val.reshape(template.shape).astype(np.float32))
        da.attrs = dict(attrs)
        da.name = name
        ds_out[name] = da
    ds_out['r1'].attrs['units'] = '1'
    ds_out.attrs['description'] = (
        f'Standard deviation of 50-year means of {vn} from the linearly detrended free runs. '
        f'block: pooled 50-yr block means (dof={acc["blk_dof"]}); ar1: pooled AR(1) estimate; '
        f'ar1_<run>: AR(1) estimate from that run alone; r1: pooled lag-1 autocorrelation of annual means.'
    )
    ds_out.attrs['segments'] = str({run: segs for run, (_, segs) in runs.items()})
    path = f'{sims_dir}/sigma50_{vn}.nc'
    ds_out.to_netcdf(path)
    print(f'>>> Saved: {path}', flush=True)


if __name__ == '__main__':
    for vn in (sys.argv[1:] or list(vn_info)):
        calc(vn)
