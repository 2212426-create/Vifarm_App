# V2 Worker Performance Reconciliation Report (VF-V2-009 — WP9)

> **Source Raw Dataset:** `V2_WORKER_PERFORMANCE.csv` (`10` Emulator E2E jobs from VF-V2-006: `T01`–`T08`, `T12`, `T13`)
> **Standardized Percentile Method:** **Linear Interpolation** (`numpy.percentile(..., method="linear")` / `pandas.Series.quantile(0.95, interpolation="linear")`)
> **Environment Caveat:** All 10 jobs in `V2_WORKER_PERFORMANCE.csv` ran against **local Firestore Emulator + local HTTP media server**. Consequently, `upload_and_seed_ms` (`7.44–10.19 ms`) measures **local seed + Firestore write time on Emulator**, **NOT** real Internet upload latency from Flutter mobile to Cloudinary!

---

## 1. Exact Reconciliation Against Reviewer Audit

The VF-V2-006 report had two methodological discrepancies compared to raw `V2_WORKER_PERFORMANCE.csv`:
1. **Percentile Formula Discrepancy:** Earlier script used floor-indexed nearest-rank `sorted_vals[int(0.95 * n) - 1]`, which for `n = 10` picks index `8` (the 9th smallest value: `4051.471 ms`) instead of linear interpolation (`4277.34995 ms`) or nearest-rank ceiling (`4462.160 ms`).
2. **Denominator Mixing:** Earlier summary reported `candidate_retrieval_ms` / `matching_ms` mean over the `n = 8` V2-active jobs while reporting `total_analysis_ms` over all `n = 10` jobs (which includes `T12` V2 exception and `T13` `V1_ONLY` rollback where V2 stage timings are `0.0 ms`).

Recomputing directly from `V2_WORKER_PERFORMANCE.csv` (`n = 10`) reproduces the Reviewer's audit figures to exact precision:

| Metric (`n = 10`, All Jobs) | Reviewer Audit Value | Recomputed Value (`numpy` linear) | Match |
|---|---:|---:|---|
| Mean `total_analysis_ms` | `2751.3536 ms` | **`2751.3536 ms`** | EXACT |
| P50 `total_analysis_ms` | `2101.798 ms` | **`2101.7980 ms`** | EXACT |
| P95 `total_analysis_ms` (Linear Interpolation) | `4277.34995 ms` | **`4277.34995 ms`** | EXACT |
| Peak Process RSS (`peak_rss_mb`) | `495.89 MB` | **`495.89 MB`** | EXACT |

---

## 2. Disaggregated Performance Breakdown (4 Explicit Slices)

### Slice A — All 10 Jobs (`T01`–`T08`, `T12`, `T13`; `n = 10`)

| Stage / Metric | Mean | P50 (Linear) | P95 (Linear) | P95 (Ceil Rank) | Min | Max |
|---|---:|---:|---:|---:|---:|---:|
| `upload_and_seed_ms` *(Emulator local, NOT Internet)* | 9.1023 ms | 9.2775 ms | 10.03465 ms | 10.1890 ms | 7.44 ms | 10.19 ms |
| `worker_queue_delay_ms` | 26.3891 ms | 24.2650 ms | 37.13575 ms | 43.5640 ms | 21.46 ms | 43.56 ms |
| `download_ms` *(Local HTTP server)* | 23.0914 ms | 16.5205 ms | 61.41945 ms | 80.2200 ms | 6.99 ms | 80.22 ms |
| `feature_extraction_ms` *(FFmpeg + pHash + DINOv2 CPU)* | 2479.5955 ms | 1836.4175 ms | 3976.30695 ms | 4119.2040 ms | 1264.15 ms | 4119.20 ms |
| `candidate_retrieval_ms` *(includes two `0.0` rows)* | 3.1537 ms | 3.5565 ms | 4.87675 ms | 4.9420 ms | 0.00 ms | 4.94 ms |
| `matching_ms` *(includes two `0.0` rows)* | 35.5859 ms | 40.0000 ms | 59.36775 ms | 61.0530 ms | 0.00 ms | 61.05 ms |
| `localization_ms` *(includes two `0.0` rows)* | 1.6113 ms | 2.2390 ms | 3.12215 ms | 3.2990 ms | 0.00 ms | 3.30 ms |
| `firestore_rw_ms` *(Emulator)* | 42.9717 ms | 42.5800 ms | 55.77405 ms | 58.1190 ms | 28.17 ms | 58.12 ms |
| **`total_analysis_ms`** | **2751.3536 ms** | **2101.7980 ms** | **4277.34995 ms** | **4462.1600 ms** | **1495.51 ms** | **4462.16 ms** |
| `current_rss_mb` | 409.6610 MB | 407.5850 MB | 446.39950 MB | 452.9200 MB | 382.89 MB | 452.92 MB |
| `peak_rss_mb` | 492.1460 MB | 492.6200 MB | 495.89000 MB | 495.8900 MB | 478.07 MB | **495.89 MB** |

### Slice B — 8 V2-Active Jobs (`T01`–`T08`; `n = 8`, excludes `T12` exception & `T13` rollback)

| Stage / Metric | Mean | P50 (Linear) | P95 (Linear) | Min | Max |
|---|---:|---:|---:|---:|---:|
| `upload_and_seed_ms` *(Emulator local)* | 9.4113 ms | 9.3560 ms | 10.06895 ms | 8.69 ms | 10.19 ms |
| `worker_queue_delay_ms` | 27.5719 ms | 24.4150 ms | 38.56425 ms | 22.70 ms | 43.56 ms |
| `download_ms` *(Local HTTP server)* | 24.9367 ms | 16.5205 ms | 65.59735 ms | 6.99 ms | 80.22 ms |
| `feature_extraction_ms` | 2406.0701 ms | 1836.4175 ms | 3958.64990 ms | 1264.15 ms | 4119.20 ms |
| **`candidate_retrieval_ms`** | **3.9421 ms** | **3.9990 ms** | **4.89125 ms** | **3.15 ms** | **4.94 ms** |
| **`matching_ms`** | **44.4824 ms** | **45.0595 ms** | **59.74225 ms** | **29.03 ms** | **61.05 ms** |
| **`localization_ms`** | **2.0141 ms** | **2.5100 ms** | **3.16145 ms** | **0.00 ms** | **3.30 ms** |
| **Combined V2 Overhead (`ret + match + loc`)** | **50.4386 ms** | — | **≤ 67.80 ms** | **32.19 ms** | **68.60 ms** |
| `firestore_rw_ms` *(Emulator)* | 45.6519 ms | 44.1135 ms | 56.29515 ms | 36.13 ms | 58.12 ms |
| **`total_analysis_ms`** | **2687.0746 ms** | **2101.7980 ms** | **4306.27490 ms** | **1495.51 ms** | **4462.16 ms** |
| `peak_rss_mb` | 491.2100 MB | 492.6200 MB | 494.74550 MB | 478.07 MB | **495.89 MB** |

### Slice C — Rollback `V1_ONLY` Job (`T13`; `n = 1`)
- `file_size_bytes`: `2,251,045` bytes
- `feature_extraction_ms`: `1745.739 ms`
- `candidate_retrieval_ms` / `matching_ms` / `localization_ms`: `0.000 ms` (V2 fully bypassed!)
- `firestore_rw_ms`: `28.168 ms`
- `total_analysis_ms`: **`1965.468 ms`** (`current_rss_mb = 452.92 MB`, `peak_rss_mb = 495.89 MB`)

### Slice D — Fault-Isolation V2 Exception Job (`T12`; `n = 1`)
- `file_size_bytes`: `10,031,326` bytes
- `feature_extraction_ms`: `3801.655 ms`
- `candidate_retrieval_ms` / `matching_ms` / `localization_ms`: `0.000 ms` (simulated V2 exception caught & isolated; V1 completed normally!)
- `firestore_rw_ms`: `36.334 ms`
- `total_analysis_ms`: **`4051.471 ms`** (`current_rss_mb = 386.82 MB`, `peak_rss_mb = 495.89 MB`)

---

## 3. Key Takeaways & Production Latency Notes
1. **V2 Matching Latency Budget:** Across all 8 V2-active jobs (`gallery = 100+ sources`), V2 retrieval + matching + localization adds **`50.44 ms` mean** (max `68.60 ms`) — **10x below the 500 ms/query matching target**.
2. **Primary Bottleneck:** CPU feature extraction (`FFmpeg` decode + `DINOv2 ViT-S/14` inference) accounts for **`89.5%`** (`2406.07 / 2687.07 ms`) of total worker analysis time.
3. **Production vs Emulator Separation:** Emulator `upload_and_seed_ms` (`9.10 ms`) and `download_ms` (`23.09 ms`) do **NOT** represent real Internet bandwidth (Flutter -> Cloudinary upload & Cloudinary -> Worker HTTPS download) or live Google Cloud Firestore network RTT. Live production stage timings (Upload, Queue Delay, Cloudinary Download, Extraction, Retrieval, Matching, Localization, Firestore R/W, Total) will be recorded separately in `V2_PRODUCTION_SMOKE_RESULTS.csv` once WP5/WP6 production smoke execution is approved.
