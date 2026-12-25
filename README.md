[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.20751456.svg)](https://doi.org/10.5281/zenodo.20751456)


# Code & data repository for _An Online Data Assimilation Framework for Reconstructing Paleoclimates in CESM_

This repository gathers the notebooks and corresponding data for the manuscript _An Online Data Assimilation Framework for Reconstructing Paleoclimates in CESM_.

The code is tested with Python 3.13, and the package [`x4c`](https://ncar.github.io/x4c/) is required to perform essential analysis and the corresponding visualization.

## Repository Structure
- `notebooks`: the directory that includes the Jupyter notebooks and the utility scripts
    - [`ppe_490ppm_DA_R0.01_loc10000.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/ppe_490ppm_DA_R0.01_loc10000.ipynb): the notebook that performs the offline PDA for the P-case
    - [`ppe_490ppm_DA_R4.00_loc10000.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/ppe_490ppm_DA_R4.00_loc10000.ipynb): the notebook that performs the offline PDA for the N-case
    - [`ppe_490ppm_DA_R0.01_CO2.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/ppe_490ppm_DA_R0.01_CO2.ipynb): the notebook that estimates the atmospheric CO2 level for the P-case (Table 2)
    - [`ppe_490ppm_DA_R4.00_CO2.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/ppe_490ppm_DA_R4.00_CO2.ipynb): the notebook that estimates the atmospheric CO2 level for the N-case (Table 2)
    - [`Fig.02.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/Fig.02.ipynb): the notebook that performs analysis and generates Fig. 2 in the main text
    - [`Fig.03.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/Fig.03.ipynb): the notebook that performs analysis and generates Fig. 3 in the main text
    - [`Fig.04.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/Fig.04.ipynb): the notebook that performs analysis and generates Fig. 4 in the main text
    - [`Fig.05.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/Fig.05.ipynb): the notebook that performs analysis and generates Fig. 5 in the main text
    - [`Fig.06.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/Fig.06.ipynb): the notebook that performs analysis and generates Fig. 6 in the main text
    - [`Fig.07.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/Fig.07.ipynb): the notebook that performs analysis and generates Fig. 7 in the main text
    - [`Fig.08.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/Fig.08.ipynb): the notebook that performs analysis and generates Fig. 8 in the main text
    - [`Fig.09.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/Fig.09.ipynb): the notebook that performs analysis and generates Fig. 9 in the main text
    - [`Fig.10.ipynb`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/Fig.10.ipynb): the notebook that performs analysis and generates Fig. 10 in the main text
    - [`calc_sigma50.py`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/calc_sigma50.py): the script that estimates the internal variability of 50-year means from the free runs (`sims/sigma50_*.nc`)
    - [`sig_utils.py`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/notebooks/sig_utils.py): the utilities that test the bias maps in Figs. 4, 5, 8, and 9 against the internal variability of 50-year means
- `sims`: the iCESM1.3 Pliocene simulated variables serving as the prior for offline DA, plus those from the online DA runs, and the standard deviation of 50-year means due to internal variability (`sigma50_*.nc`)
- `prior`: the iCESM1.3 Pliocene model priors, including the Truth run
- `recons`: the offline DA based reconstructions, plus the data for internal variability diagnostics
- `pseudoproxy`: the pseudoproxy data and the corresponding SST field from the Truth run
- `CESM_scripts`: the scripts for running the iCESM1.3 online DA framework
    - [`run_online_DA.zsh`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/run_online_DA.zsh): the script to run the two-phase online PDA (SR → FR) for the prior members of the P- or N-case
    - [`run_SR.zsh`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/run_SR.zsh): the script to run the standard restoring (SR) case of one member, and hook the FR case to its end
    - [`run_FR.zsh`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/run_FR.zsh): the script to run the fixed-tendency restoring (FR) case of one member
    - [`make_restoring_target.py`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/make_restoring_target.py): the script that generates the restoring target fields for the SR and FR cases
    - [`config.zsh`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/config.zsh): the site and experiment settings, including the branch dates of the free runs
    - [`lib.zsh`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/lib.zsh): the functions shared by `run_SR.zsh` and `run_FR.zsh`
    - [`postrun_chain.zsh`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/postrun_chain.zsh) and [`sr2fr.pbs`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/sr2fr.pbs): the hook and the batch job that start the FR case once the SR case is finished
    - [`gen_ts.py`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/gen_ts.py) and [`gen_ts.pbs`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/gen_ts.pbs): the script and the batch job that generate the timeseries of a finished SR or FR case with `x4c`
    - [`fix_interim_rpointers.zsh`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/fix_interim_rpointers.zsh): the script called by `gen_ts.pbs` to make the interim restart sets usable as branch points
    - [`forcing_pt_interior_fixed.F90`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/forcing_pt_interior_fixed.F90) and [`forcing_s_interior_fixed.F90`](https://github.com/fzhu2e/paper-OnlinePDA_CESM/blob/main/CESM_scripts/forcing_s_interior_fixed.F90): the modified iCESM1.3 Fortran source code for the fixed-tendency restoring (FR) of temperature and salinity

## Running the two-phase online PDA

In both the P-case (R=0.01) and the N-case (R=4.00), the truth is the 490 ppm run, and the prior members are the 285 ppm (`1xCO2`), `350ppm`, `400ppm`, and 570 ppm (`2xCO2`) runs.

```zsh
cd CESM_scripts
./run_online_DA.zsh -n P          # dry run: print the settings of the four P-case members and run the checks
./run_online_DA.zsh P             # run the P-case
./run_online_DA.zsh N 350ppm      # run the N-case for the 350 ppm member only
```

By default, both SST and SSS are restored, and the restoring target is the monthly offline PDA posterior of each member.

## How to cite this repository
This repository can be cited with DOI: [10.5281/zenodo.20751456](https://doi.org/10.5281/zenodo.20751456)