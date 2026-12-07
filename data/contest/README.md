# CrunchCo contest dataset (downloaded at setup)

This folder holds no data. The 17 CSV files of the "Holiday Rush" contest dataset are downloaded when the
application is installed, from
[isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup)
at the pinned commit `90f15b90705043aab2cd79092db925acc3604a62`, folder `dataset/` (the repository the
contest's Open Exchange listing links). [`manifest.json`](manifest.json) lists the commit, the download
address, and the size and SHA-256 sum of every file.

- The install step (`FEFO.Data.Contest`, run by the IPM Activate step and so by the Docker build) downloads
  each file over HTTPS, keeps it only when its size and SHA-256 match the manifest, and stores it in
  `<mgr>/fefo/data/contest/` inside the container, where the loader reads it. If a file cannot be downloaded
  or does not match, the install stops and says which file, from where, and why.
- The Python tests download the same files into this folder (`tests/py/contest_data.py`, same checks);
  git ignores them.

The data is a snapshot of CrunchCo Distribution as of Friday 2026-12-11, covering 2026-11-20 to
2027-01-31: 17 files, 30,938 data rows. It is distributed under the setup repository's MIT licence
(Copyright (c) 2026 InterSystems Corporation), reproduced in [LICENSE](LICENSE). The application maps the
friendly headers onto SCO's SC_Data columns when it loads them (see `python/fefo_dataset.py`); two columns
have no place in the SCO data model and are not loaded: `products.csv` ImageUrl and `salesOrders.csv` Type.
