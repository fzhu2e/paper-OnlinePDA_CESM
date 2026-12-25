'''Significance of the bias maps (Figs. 3, 4, 7, 8) against the internal variability of 50-year means.

A bias is marked significant where |X - Truth| > 2 * sigma50, where sigma50 (sims/sigma50_{vn}.nc, field "block",
from calc_sigma50.py) is the standard deviation of 50-year block means of the free runs due to internal
variability (see sigma50_distribution.ipynb for the distribution of the block means).
'''
import cartopy.crs as ccrs
import numpy as np
import xarray as xr


def load_sigma50(vn, sims_dir='../sims'):
    '''sigma50 of vn regridded like the plotted fields.'''
    da = xr.open_dataset(f'{sims_dir}/sigma50_{vn}.nc')['block']
    # regrid the variance rather than the standard deviation
    return np.sqrt((da**2).x.regrid())


def assess(diff, sigma50, k=2):
    '''Return the mask of |diff| > k * sigma50 and its area fraction among the valid points.'''
    valid = np.isfinite(diff) & np.isfinite(sigma50)
    sig = (abs(diff) > k * sigma50) & valid
    w = np.cos(np.deg2rad(diff['lat'])).broadcast_like(diff).where(valid)
    return sig, float((w * sig).sum() / w.sum())


def stipple(ax, sig, hatch='...', color='k', lw=0.3):
    '''Stipple the significant points of a regridded (lat, lon) mask on a GeoAxes.'''
    import matplotlib as mpl
    with mpl.rc_context({'hatch.color': color, 'hatch.linewidth': lw}):
        ax.contourf(
            sig['lon'], sig['lat'], sig.astype(float).values,
            levels=[0.5, 1.5], colors='none', hatches=[hatch],
            transform=ccrs.PlateCarree(),
        )
