# KostalMonitor

High-resolution real-time monitoring for **Kostal solar inverters** (PLENTICORE plus, PIKO IQ/CI) and **Kostal Smart Energy Meters (KSEM G1/G2)** via SunSpec Modbus TCP, written in **Ada 2022**.

> [!NOTE]
> **Unofficial community project:** KostalMonitor is an independent open-source project and is **not** affiliated with, endorsed by, sponsored by, or officially connected to **KOSTAL Solar Electric GmbH** or **KOSTAL Industrie Elektrik GmbH**. All product and brand names (including KOSTAL, PLENTICORE, PIKO, KSEM, and SunSpec) are trademarks or registered trademarks of their respective owners and are used solely for descriptive compatibility purposes.

## Architecture

- **Modbus/SunSpec Polling**: [`AdaModbus`](https://github.com/flottokarotto/AdaModbus) — persistent TCP connections with coalesced FC03 block reads, drift-free `delay until` pacing down to **100 ms**, and **oversampled ZOH-discretized PT1 anti-aliasing filtering** prior to database decimation.
- **Database**: [`ada-sqlite-thin`](https://github.com/flottokarotto/ada-sqlite-thin) — SQLite in **WAL mode** (`synchronous=NORMAL`), prepared statements, batched write transactions on a dedicated writer task, lock-free read-only queries, clock-jump-safe surrogate `id` primary keys (`user_version = 2`), and configurable **FIFO ring-buffer overflow eviction** (`--max-samples`, default `2000000` rows per table ≈ `1 GB`, `0` = unlimited).
- **JSON**: [`ada-json`](https://github.com/flottokarotto/ada-json) — DOM construction, RFC 8259 serialization, and validation with native `Int_64` support.
- **Web Server / REST API & WebSockets**: **Ada Web Server (AWS)** — serves the JSON/CSV REST API, the built React frontend, and a native **RFC-6455 WebSocket push stream** (`WS /ws` via `AWS.Net.WebSocket.Registry`).
- **Frontend**: **React 19 + TypeScript + Vite + Recharts** — dark real-time dashboard with DE/EN language toggle, animated energy flow diagram, 3-phase phasor diagrams, per-string MPPT view, 3-phase KSEM analysis, battery status, daily energy balance, and CSV export.

## Screenshots

### Overview — Live Energy Flow & Power Timeline

![KostalMonitor Overview](docs/screenshots/overview.jpg)

### Phasor — Three-Phase Grid (KSEM) & Inverter (AC) Diagrams

![KostalMonitor Three-Phase Phasor Diagrams](docs/screenshots/phasor.jpg)

## Prerequisites

- **Alire (`alr`)** >= 2.0 (automatically selects `gnat_native ^14.0` for compatibility with `aws 25.2.0`)
- **`make`**, **`libssl-dev`**
- **Node.js 20+** and **`npm`** (to build the React dashboard)

## Build

Using the included [Makefile](Makefile) (builds the React frontend incrementally when sources change):

```bash
make              # frontend + Ada backend (release, -O2)
make dev          # frontend + Ada backend (debug + assertions)
make frontend     # React dashboard only -> web/dist
make backend      # Ada backend only (release) -> bin/kostal_monitor
make test         # build & run Ada unit/integration tests
make clean        # remove build artifacts (keeps *.db and node_modules)
```

Or manually without `make`:

```bash
# 1. Build React dashboard -> web/dist
cd frontend
npm install
npm run build
cd ..

# 2. Build Ada backend -> bin/kostal_monitor
alr build --release -- -XKOSTAL_BUILD_MODE=release
```

## Usage

### Production (Inverter + KSEM)

```bash
./bin/kostal_monitor \
  --inverter-host 192.168.1.50 --inverter-port 1502 --inverter-unit 71 \
  --inverter-interval-ms 1000 --inverter-db-interval-ms 5000 --inverter-filter-tau-ms 5000 \
  --ksem-host 192.168.1.100 --ksem-port 502 --ksem-unit 1 \
  --ksem-interval-ms 200 --ksem-db-interval-ms 2000 --ksem-filter-tau-ms 2000 \
  --db kostal_monitor.db \
  --http-port 8080
```

Or using a configuration file:

```bash
cp kostal_monitor.conf.example kostal_monitor.conf
./bin/kostal_monitor --config kostal_monitor.conf
```

### Demo / Simulation Mode (No Hardware Required)

```bash
./bin/kostal_monitor --simulate --http-port 8080 --inverter-interval-ms 250 --ksem-interval-ms 200
```

Starts two real SunSpec Modbus TCP servers on `127.0.0.1:11502` (PLENTICORE plus 10 with models `1, 103, 124, 160, 802`) and `127.0.0.1:10502` (KSEM G2 with models `1, 203`). After a 15 s nominal warm-up, the simulator cyclically injects realistic grid and inverter disturbances every 30 s (over-/under-voltage, voltage unbalance, under-/over-frequency, heatsink over-temperature, inverter fault, and battery alarm) so the event log and raw waveform viewer populate automatically.

Open `http://localhost:8080` in your browser.

## REST & WebSocket API

### Real-Time WebSocket Stream (`WS /ws`)

The React dashboard connects to `ws://<host>:<port>/ws` for server-pushed updates instead of high-frequency REST polling:

| Message `type` | Trigger | Description |
|---|---|---|
| `"live"` | On connect & whenever new live telemetry arrives | Full live snapshot (`inverter`, `ksem`, `derived`, `stats`, `active_events`) |
| `"sample"` | Each decimated DB sample (`2 s` KSEM / `5 s` inverter) | Incremental `history_point`, `ksem_phase`, and `mppt` entries appended directly to open charts |
| `"event"` | Immediately on event open/escalation/clear/trace | Triggers instant UI event log refresh (no polling delay) |

### REST Endpoints

| Endpoint | Description |
|---|---|
| `GET /metrics` | Prometheus text exposition format (`0.0.4`) with live powers, voltages, currents, frequency, PF, energy counters, battery SOC, MPPT strings, poller health/RTT, active events, and cached SQLite stats |
| `GET /api/health` | Liveness/readiness check returning HTTP `200` (`status: "ok"`) when the DB writer and all enabled pollers are healthy, or HTTP `503` (`"degraded"` / `"unhealthy"` / `"stopping"`) otherwise (always public) |
| `GET /api/auth/status` | Returns `{"auth_required": <bool>, "authenticated": <bool>}` (always public) |
| `POST /api/auth/login` | Exchanges `{"password": "..."}` for an `HttpOnly` `kostal_session` cookie (rate-limited after 5 failed attempts) |
| `POST /api/auth/logout` | Revokes the active session token and clears the `kostal_session` cookie |
| `GET /api/live` | Latest telemetry snapshot (inverter, MPPT, battery, KSEM incl. per-phase `va`/`var`, derived balance, poller stats) |
| `GET /api/history?from=<ms>&to=<ms>&buckets=<n>` | Time series (raw millisecond resolution for short windows, automatic SQL bucketing with min/max for longer windows) |
| `GET /api/mppt/history?from=<ms>&to=<ms>&buckets=<n>` | Per-string MPPT time series (V, A, W) |
| `GET /api/ksem/phases?from=<ms>&to=<ms>&buckets=<n>` | 3-phase history (L1/L2/L3 W, V, A, frequency, VA, VAR, PF) |
| `GET /api/grid/quality?from=<ms>&to=<ms>` | EN 50160 power-quality report (10-min RMS voltages/unbalance, 10-s frequency percentiles), automatic load-step grid impedance estimation (`R_L`, `R_L+N`, `R_N`), and per-phase load asymmetry |
| `GET /api/energy/summary?days=<n>&granularity=hour\|day\|month\|year` | Long-term energy balance from permanent rollups (yield, grid import/export, consumption, autarky %, self-consumption %, peak PV/load, min/max voltage & frequency, plus lifetime totals) |
| `GET /api/events?from=<ms>&to=<ms>&limit=<n>&severity=<...>&source=<...>` | Recorded power-quality & system events (summary + event list, newest first) |
| `GET /api/events/trace?id=<n>` | Event metadata plus captured raw pre-/during-/post-trigger waveform trace |
| `GET /api/status` | Device metadata, poller statistics, config summary (incl. `max_samples`, `max_events`, DB intervals, PT1 `tau`, and `event_thresholds`), and SQLite row counts / file size |
| `GET /api/export.csv?table=inverter\|ksem\|mppt\|events\|hourly\|daily&from=<ms>&to=<ms>` | CSV export for the selected time window |

### Optional Password Protection

Set `auth_password` in `kostal_monitor.conf` (or `KOSTAL_AUTH_PASSWORD` / `--auth-password`) to protect the dashboard, `/api/*`, `/metrics`, and `/ws` with a single shared password (empty = disabled):

- **Browser UI & WebSocket**: Signs in via `POST /api/auth/login` and stores a 30-day `HttpOnly; SameSite=Lax` session cookie (`kostal_session`; `; Secure` is added automatically when `X-Forwarded-Proto: https` is set by a reverse proxy).
- **Scrapers & Scripts** (Prometheus, Home Assistant, `evcc`, `curl`): Send `Authorization: Bearer <password>` or HTTP Basic auth (any username, password = `auth_password`).
- **Always public**: `GET /api/health`, `/api/auth/*`, and static frontend assets so the login screen can load.
- **Brute-force guard**: 5 consecutive failed logins trigger a 10-second lockout (HTTP `429`).

## Integrations (Prometheus, Grafana, Home Assistant, evcc)

Ready-to-use configurations for **Prometheus** (`GET /metrics`), **VictoriaMetrics**, **Grafana**, **Home Assistant** (`rest:` sensors incl. Energy Dashboard counters), and **`evcc`** (custom HTTP meters sharing `/api/live`) are documented in [docs/integrations.md](docs/integrations.md).

## Signal Processing & Smoothing (ZOH PT1 Oversampling & Decimation)

Decimating a polled telemetry stream down to a slower SQLite write rate ($f_{\text{db}} \ll f_{\text{poll}}$) can fold load transients or cloud-edge irradiance swings above $f_N = f_{\text{db}}/2$ into the baseband as alias frequencies. **KostalMonitor** therefore decouples the **field acquisition rate** ($f_{\text{poll}}$) from the **SQLite storage rate** ($f_{\text{db}}$) using a single, jitter-resilient **oversampling → ZOH-PT1 smoothing/low-pass → decimation** pipeline (`src/monitor-filter.ads/.adb`), while preserving **undamped raw extrema** and **raw event triggers** ahead of the filter.

### 1. Frequency Regimes & Why Post-Filtering Cannot Undo Aliasing

Two distinct frequency bands exist in a residential PV / smart-meter installation:

| Band | Typical Sources | Where Anti-Aliasing Happens |
|---|---|---|
| $50\text{ Hz}$ fundamental & harmonics ($100\text{ Hz} \dots \text{kHz}$) | AC sine wave, inverter PWM, switching loads | **Inside the hardware**: both KSEM and PLENTICORE sample at kHz rates and integrate RMS/active/reactive power over integer grid cycles before updating Modbus registers. |
| Sub-Hz to few-Hz transients ($0.05\text{–}2.5\text{ Hz}$) | Pulsed induction hobs, PWM heating rods, compressor cycling, fast cloud edges | **Inside KostalMonitor**: a slow poll alone irreversibly folds components above $f_N = f_{\text{db}}/2$ into the baseband as alias frequencies. |

By the **Nyquist–Shannon sampling theorem**, band-limiting **must happen before decimation**:

$$f_{\text{alias}} = \bigl\lvert f - k \cdot f_{\text{db}} \bigr\rvert \quad \text{for } k \in \mathbb{Z} \text{ such that } f_{\text{alias}} \in \bigl[0, f_{\text{db}}/2\bigr]$$

Applying a low-pass filter *after* polling slowly at $T_{\text{db}}$ cannot separate aliased energy from real slow signals — the spectral folding has already occurred at the sampler. Oversampling at $T_{\text{poll}} \ll T_{\text{db}}$, filtering digitally with a PT1 element, and only then decimating to $T_{\text{db}}$ preserves the baseband while attenuating fold-over components.

### 2. Pipeline Architecture & Default Parameters

```
SunSpec Modbus TCP          Exact ZOH PT1 Filter             Decimator (M = T_db / T_poll)
 (high rate f_poll)         (per analog channel)              (Persist = True every T_db)
┌──────────────────┐       ┌─────────────────────┐          ┌──────────────────────────────┐
│ Inverter: 1.0 Hz │──────►│ y_k = y_{k-1} +     │─────────►│ SQLite: 0.2 Hz  (5000 ms)    │
│ KSEM:     5.0 Hz │       │   α_k (x_k - y_{k-1})│    │    │ SQLite: 0.5 Hz  (2000 ms)    │
└──────────────────┘       └─────────────────────┘    │    └──────────────────────────────┘
                                                       │
                                                       └───► Live State / Web UI (/api/live)
                                                             (updated at full f_poll)
```

| Parameter | Inverter (default) | KSEM (default) | Formula |
|---|---|---|---|
| Poll interval $T_{\text{poll}}$ / rate $f_{\text{poll}}$ | `1000 ms` (`1.0 Hz`) | `200 ms` (`5.0 Hz`) | $f_{\text{poll}} = 1/T_{\text{poll}}$ |
| DB write interval $T_{\text{db}}$ / rate $f_{\text{db}}$ | `5000 ms` (`0.2 Hz`) | `2000 ms` (`0.5 Hz`) | $f_{\text{db}} = 1/T_{\text{db}}$ |
| Decimation factor $M$ | `5` | `10` | $M = T_{\text{db}} / T_{\text{poll}}$ |
| DB Nyquist frequency $f_N$ | `0.100 Hz` | `0.250 Hz` | $f_N = f_{\text{db}} / 2$ |
| PT1 time constant $\tau$ | `5000 ms` (`5.0 s`) | `2000 ms` (`2.0 s`) | Configurable ($\tau = 0$ disables) |
| $-3\text{ dB}$ cutoff frequency $f_c$ | `0.0318 Hz` | `0.0796 Hz` | $f_c = 1 / (2\pi\tau)$ |
| Attenuation at $f_N$ | **$-10.4\text{ dB}$** | **$-10.4\text{ dB}$** | $20\log_{10}\bigl\lvert H(j 2\pi f_N)\bigr\rvert$ |
| Attenuation at $f_{\text{db}}$ (DC alias) | **$-16.1\text{ dB}$** | **$-16.1\text{ dB}$** | $20\log_{10}\bigl\lvert H(j 2\pi f_{\text{db}})\bigr\rvert$ |
| Attenuation at $f_{\text{poll}}/2$ | **$-23.9\text{ dB}$** | **$-30.0\text{ dB}$** | $20\log_{10}\bigl\lvert H(j\pi f_{\text{poll}})\bigr\rvert$ |
| Approx. retention at `1 GB` (`2,000,000` rows) | **~115 days** | **~46 days** | $N_{\max} \cdot T_{\text{db}}$ |

> Choosing $\tau = T_{\text{db}}$ sets $\omega_N \tau = \pi$, giving a clean, jitter-resilient balance between smoothing / moderate aliasing attenuation ($-10.4\text{ dB}$ at $f_N$, $-16.1\text{ dB}$ at $f_{\text{db}}$) and transient responsiveness. Because a **first-order PT1 rolls off at $-20\text{ dB/dec}$**, it is best understood as **smoothing with moderate anti-aliasing** — not a brick-wall stopband guarantee. If stronger attenuation is desired for strongly pulsed loads, increase $\tau$ to $2 T_{\text{db}}$ (e.g. `4000 ms` on KSEM).

### Why a Single ZOH-PT1 (Instead of a Steep FIR) + Raw-Extrema Preservation

A higher-order FIR (or polyphase FIR) low-pass filter offers sharper stopband attenuation if strict brick-wall anti-aliasing is required. **KostalMonitor** intentionally uses **one single ZOH-PT1 filter** across both devices for four practical reasons:

1. **Variable Modbus RTT jitter**: On real inverter hardware, response latency fluctuates (~`350–650 ms`), violating the equidistant sampling assumption of fixed-tap FIR filters. The exact ZOH-PT1 ($\alpha_k = 1 - e^{-\Delta t_k/\tau}$) remains exact and unconditionally stable under arbitrary jitter.
2. **Zero overshoot (0% ringing)**: Steep FIR filters exhibit Gibbs ringing on sharp load steps (e.g. ovens, heat pumps), which would distort step amplitudes and interfere with EN 50160 load-step impedance estimation. A PT1 has a strictly positive impulse response and zero overshoot.
3. **Single-parameter simplicity**: One time constant $\tau$ works across any combination of poll and DB write intervals without recalculating filter kernels.
4. **No lost peaks or transients**: Fast faults are evaluated on the **unfiltered pre-PT1 stream** in `Monitor.Events`, and every decimation window tracks **undamped raw extrema** (`peak_pv_w`, `peak_load_w`, `peak_import_w`, `peak_export_w`, `voltage_min/max`, `freq_min/max`) before the PT1 filter and feeds them into the permanent `hourly_summary` / `daily_summary` rollups.

### 3. Continuous-Time PT1 System Dynamics

A PT1 (proportional first-order lag) element obeys the linear constant-coefficient ODE:

$$\tau \frac{dy(t)}{dt} + y(t) = x(t)$$

with Laplace transfer function (single real pole at $s = -1/\tau$):

$$H(s) = \frac{Y(s)}{X(s)} = \frac{1}{1 + \tau s}$$

Evaluating along the imaginary axis $s = j\omega$ ($\omega = 2\pi f$) yields:

**Magnitude response (Bode gain):**

$$\bigl\lvert H(j\omega)\bigr\rvert = \frac{1}{\sqrt{1 + (\omega\tau)^2}}, \qquad \lvert H\rvert_{\text{dB}} = -10 \log_{10}\bigl(1 + (\omega\tau)^2\bigr)$$

At the cutoff frequency $f_c = \frac{1}{2\pi\tau}$ ($\omega_c\tau = 1$), $\lvert H(j\omega_c)\rvert = 1/\sqrt{2} \approx -3.01\text{ dB}$. For $\omega\tau \gg 1$, the slope approaches **$-20\text{ dB/decade}$**.

**Phase response:**

$$\varphi(\omega) = -\arctan(\omega\tau)$$

**Group delay:**

$$\tau_g(\omega) = -\frac{d\varphi}{d\omega} = \frac{\tau}{1 + (\omega\tau)^2} \quad \Longrightarrow \quad \tau_g(0) = \tau$$

Low-frequency trends are simply delayed by approximately $\tau$ seconds without distortion or ringing (zero overshoot, monotonically positive impulse response).

**Step response** for a unit step $x(t) = u(t)$ from $y(0) = 0$:

$$y(t) = 1 - e^{-t/\tau}$$

- $t = 1\tau$: `63.21%`
- $t = 3\tau$: `95.02%`
- $t = 5\tau$: `99.33%`

### 4. Exact Zero-Order-Hold (ZOH) Discretization

Because Modbus TCP polling exhibits real-world round-trip-time (RTT) jitter (especially on inverters where RTT can vary between `400 ms` and `600 ms`), fixed-step forward Euler ($y_k = y_{k-1} + \frac{T}{\tau}(x_k - y_{k-1})$) introduces gain errors and can even become unstable if $\Delta t_k > 2\tau$.

Instead, KostalMonitor uses the **exact zero-order-hold (ZOH)** discretization driven by the monotonic clock delta $\Delta t_k = t_k - t_{k-1}$ (`Monitor.Time.Monotonic_Ms`):

$$y_k = y_{k-1} + \alpha_k (x_k - y_{k-1}), \qquad \alpha_k = 1 - e^{-\Delta t_k / \tau}$$

Properties of this formulation (implemented in `Long_Float` precision):

1. **Exact time-step invariance**: For a piecewise-constant input, $N$ small steps summing to $\sum \Delta t_k = \Delta T$ produce the *identical* state as a single step of duration $\Delta T$ (verified by unit test: $10 \times 200\text{ ms} \equiv 1 \times 2000\text{ ms}$).
2. **Unconditional stability**: For every $\Delta t_k \ge 0$ and $\tau > 0$, $\alpha_k \in [0, 1)$, so the discrete pole $p_k = 1 - \alpha_k = e^{-\Delta t_k/\tau}$ always lies strictly inside the unit circle. For $\Delta t_k / \tau \ge 50$, $\alpha_k$ saturates cleanly to `1.0` to avoid underflow.
3. **Cold-start initialization**: On the first valid sample (and after any reconnect via `Reset`), the filter state snaps directly to `Raw` instead of starting from `0.0` — eliminating artificial startup ramps on voltages (`230 V`), grid frequency (`50 Hz`), and battery SoC.
4. **NaN / invalid-float guard**: Non-finite inputs (`not Val'Valid`) hold the previous valid state rather than poisoning the IIR accumulator.
5. **Independent of wall-clock jumps**: $\Delta t_k$ uses the monotonic clock, so NTP step adjustments never perturb filter dynamics.

### 5. Channel Classification — Why Cumulative Energy Counters Are Never Filtered

Not every register is suited for a PT1 filter:

- **Filtered (instantaneous analog quantities)**: Active/apparent/reactive power (`W`, `VA`, `VAR`), phase voltages (`V`), currents (`A`), grid frequency (`Hz`), power factor (`PF`), temperatures (`°C`), battery `SOC`/`SOH`/cell voltages, and per-string MPPT `V`/`A`/`W`.
- **Never filtered (discrete states & diagnostics)**: `ts_ms`, `op_state`, `has_storage`, `bat_cycles`, `bat_status`, `bat_alarm`, `mppt_count`, `rtt_ms`.
- **Never filtered (cumulative energy counters)**: `ac_energy_wh`, `total_imp_wh`, `total_exp_wh`.

A PT1 is a **Type-0** system. On a constant-power load producing an energy ramp $E(t) = P \cdot t$, its Laplace transform error is:

$$E_{\text{err}}(s) = \bigl(1 - H(s)\bigr)\frac{P}{s^2} = \frac{\tau s}{1 + \tau s}\frac{P}{s^2} \quad \xrightarrow{\text{Final Value Theorem}} \quad e_\infty = \lim_{s \to 0} s E_{\text{err}}(s) = \tau \cdot P$$

Filtering energy counters would introduce a **permanent steady-state lag error proportional to power** and distort energy deltas across load transitions.

### 6. Tuning & Configuration

All parameters can be set via CLI flags or the config file (`kostal_monitor.conf`):

| CLI Flag | Config Key | Default | Notes |
|---|---|---|---|
| `--inverter-interval-ms` | `inverter_interval_ms` | `1000` | Fast poll interval ($\ge 100\text{ ms}$) |
| `--inverter-db-interval-ms` | `inverter_db_interval_ms` | `5000` | Decimated SQLite write interval ($\ge 100\text{ ms}$) |
| `--inverter-filter-tau-ms` | `inverter_filter_tau_ms` | `5000` | PT1 time constant $\tau$ in ms (`0` = bypass filter) |
| `--ksem-interval-ms` | `ksem_interval_ms` | `200` | Fast poll interval ($\ge 100\text{ ms}$) |
| `--ksem-db-interval-ms` | `ksem_db_interval_ms` | `2000` | Decimated SQLite write interval ($\ge 100\text{ ms}$) |
| `--ksem-filter-tau-ms` | `ksem_filter_tau_ms` | `2000` | PT1 time constant $\tau$ in ms (`0` = bypass filter) |

To disable both filtering and decimation (raw 1:1 logging), set `--ksem-filter-tau-ms 0 --ksem-db-interval-ms 200` (and analogously for the inverter).

## Event Recorder (Raw Pre-PT1 Fault & Grid-Quality Capture)

Every incoming **unfiltered, undecimated** sample is evaluated by `src/monitor-events.ads/.adb` *before* it enters the PT1 anti-aliasing filter. Short voltage spikes, dips, or frequency excursions are therefore captured reliably even when the SQLite time series is decimated to `2 s` / `5 s`.

- **Pre-/during-/post-trigger waveform capture**: Each analog channel keeps a 15-sample ring buffer (`3 s` at `200 ms`). On trigger, pre-trigger samples, the fault duration, and post-trigger recovery samples are serialized into `events.trace_json` (up to `120` raw points) and rendered as an interactive waveform chart in the **Events** tab.
- **Hysteresis & severity escalation**: Prevents event chatter near limits (`2 V` voltage, `0.03 Hz` frequency, `0.5%` unbalance, `3 °C` temperature) and escalates active events from `warning` to `critical` if severe thresholds are crossed.
- **No duplicate grid events**: When KSEM is enabled, grid voltage/frequency/unbalance events come exclusively from KSEM (`200 ms` resolution); inverter grid events activate automatically only when KSEM is disabled.

| CLI Flag | Config Key | Default | Condition |
|---|---|---|---|
| `--event-v-high` | `event_v_high` | `253.0` V | EN 50160 `+10%` (`critical` $\ge 264.5\text{ V}$) |
| `--event-v-low` | `event_v_low` | `207.0` V | EN 50160 `-10%` (`critical` $\le 184.0\text{ V}$) |
| `--event-v-unbalance` | `event_v_unbalance` | `2.0` % | Phase voltage unbalance (`critical` $\ge 2\times$) |
| `--event-f-high` | `event_f_high` | `50.20` Hz | VDE-AR-N 4105 (`critical` $\ge 50.50\text{ Hz}$) |
| `--event-f-low` | `event_f_low` | `49.80` Hz | VDE-AR-N 4105 (`critical` $\le 49.50\text{ Hz}$) |
| `--event-temp-high` | `event_temp_high` | `70.0` °C | Inverter cabinet / heatsink (`critical` $+10\text{ °C}$) |
| `--max-events` | `max_events` | `10000` | FIFO ring-buffer limit (`0` = unlimited) |

Discrete events (`inverter_fault` on SunSpec `Op_State = 7`, `battery_alarm` on Model 802 `Evt1`, and `device_offline` on connection loss) are always logged with severity `critical`. Active hardware event bitfields from **SunSpec Models `103` (`Evt1`/`EvtVnd1`), `160` (`Evt`), `802` (`Evt1`), and `203` (`Evt`)** are decoded inside the existing coalesced Modbus reads (zero extra round-trips) into named channels (e.g., `grid_disconnect`, `input_over_voltage`, `under_voltage`, `over_voltage`) and exposed on `/metrics` as `kostal_sunspec_event_flags`.

## Hardware & SunSpec Measurement Notes

Observed on real **KOSTAL Smart Energy Meter G2** (`Model 203`) and **PLENTICORE plus10** (`Model 103`) hardware:

- **Grid frequency offset between KSEM and PLENTICORE**: Both devices measure frequency against their own internal oscillator. A constant offset of ~15–20 mHz (~300–400 ppm) is typical due to crystal tolerance and inverter thermal drift (well within VDE-AR-N 4105 accuracy limits). The KSEM's dedicated energy-metering IC stays much closer to the long-term 50.000 Hz European grid average and is therefore used as the primary reference for frequency events. In the SQLite history, the two curves can also diverge dynamically because the default PT1 filter time constants differ (`τ = 2 s` for KSEM vs `τ = 5 s` for the inverter).
- **KSEM apparent power ($S_1 < U \cdot I$) and capacitive nighttime reactive power**: Per-phase currents `AphA/B/C` are measured as **True-RMS** (including harmonics from switched-mode power supplies, LEDs, and IT loads), whereas `VA` and `PF` in SunSpec Model 203 report the fundamental vector apparent power $S_1 = \sqrt{P^2 + Q^2}$ and displacement factor $\cos\varphi = P / S_1$ **without** distortion power $D$. At low evening/nighttime base loads, SMPS EMI input capacitors together with the inverter's AC EMC/LCL filter capacitors (connected even when `Op_State = OFF`) produce a noticeably capacitive (negative) reactive power $Q$.
- **KSEM line-to-line voltages unimplemented**: The KSEM returns `0x8000` (*not implemented*) for `PPV` and `PhVphAB/BC/CA`. The dashboard derives line-to-line voltages from the measured phase-to-neutral voltages assuming a 120° balanced grid via $U_{ab} = \sqrt{U_a^2 + U_b^2 + U_a U_b}$.
- **PLENTICORE Model 103 firmware quirks**:
  - In `OFF` state (`W = 0`, `VA = 0`), the inverter firmware can report a bogus non-zero reactive power register (`0x69A1 = 27041 var`). `Monitor.Modbus_Kostal.Sanitize_Sample` clamps `AC_VAR` to `0` whenever `|Q| > max(|S|, |P|) · 1.25 + 100`.
  - The inverter also reports a hardcoded `PF = 1.000` (`1000 × 10⁻³`) both when idle and during periods with real reactive power. The UI renders `—` when current and power are zero, and falls back to $|P| / S$ whenever a reported `PF ≈ 1.000` contradicts `|Q| > 20 var`.
  - When charging a connected battery with zero AC output (`Op_State = 4`, MPPT active), Model 103 `DCW` reports the **net DC-bus surplus** ($\approx P_{\text{PV}} - P_{\text{bat,chg}}$) while aggregate `DCV`/`DCA` report `0`. KostalMonitor therefore computes `dc_power_w` directly from the sum of valid **Model 160** MPPT strings and derives hybrid inverter efficiency across both AC and battery paths: $\eta = (P_{\text{AC}} + P_{\text{bat,chg}}) / (P_{\text{PV}} + P_{\text{bat,dis}})$.
- **PLENTICORE Model 802 battery polarity & status**: Model 802 reports negative `W`/`A` while **charging** (opposite to KostalMonitor's `+ = charging, - = discharging` convention) and leaves `ChaSt = 0` (*Off*) even during active charging. `Monitor.Modbus_Kostal` negates `W`/`A` on decode and derives the charge state from power flow and SOC when `ChaSt = 0`.
- **Single source of truth for duplicate grid metrics**: Whenever a KSEM is configured, KostalMonitor prefers the KSEM's higher-precision grid frequency and L1/L2/L3 phase voltages over the inverter's duplicates. The inverter's `ac_voltage_l1..l3` and `ac_freq_hz` are stored as `NULL` in SQLite (`inverter_samples`), returned as `null` in `/api/live`, and hidden in the inverter UI/phasor table (with KSEM voltages still driving the SVG dial reference axes). In inverter-only setups without a KSEM, all inverter grid metrics are recorded and displayed automatically.

## Database Schema (SQLite)

The database runs in **WAL mode** with schema version `PRAGMA user_version = 4` (automatically migrated in place from `v1`/`v2`/`v3` on startup, including automatic backfill of permanent rollups from existing raw samples):

```sql
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA temp_store = MEMORY;
PRAGMA cache_size = -16000;
PRAGMA foreign_keys = ON;
PRAGMA user_version = 4;
```

### Tables

```sql
-- Discovered SunSpec devices (metadata from Model 1 + model list)
CREATE TABLE IF NOT EXISTS devices (
  role TEXT PRIMARY KEY,          -- 'inverter' | 'ksem'
  host TEXT,
  port INTEGER,
  unit_id INTEGER,
  manufacturer TEXT,
  model TEXT,
  serial TEXT,
  firmware TEXT,
  models_csv TEXT,                -- e.g. '1,103,113,120,123,160,802'
  updated_ms INTEGER
);

-- Inverter samples (SunSpec Models 101-103, optional 124/802)
CREATE TABLE IF NOT EXISTS inverter_samples (
  id INTEGER PRIMARY KEY,         -- Monotonic surrogate key (immune to clock jumps)
  ts_ms INTEGER NOT NULL,         -- UTC Unix epoch in milliseconds
  ac_power_w REAL,
  ac_voltage_l1 REAL,             -- NULL when KSEM is active
  ac_voltage_l2 REAL,             -- NULL when KSEM is active
  ac_voltage_l3 REAL,             -- NULL when KSEM is active
  ac_current_a REAL,
  ac_freq_hz REAL,                -- NULL when KSEM is active
  ac_va REAL,
  ac_var REAL,
  ac_pf REAL,
  ac_energy_wh REAL,
  dc_power_w REAL,
  dc_voltage_v REAL,
  dc_current_a REAL,
  cabinet_temp_c REAL,
  heatsink_temp_c REAL,
  op_state INTEGER,
  bat_soc_pct REAL,               -- NULL if no battery detected
  bat_power_w REAL,               -- + charging, - discharging
  bat_voltage_v REAL,
  bat_current_a REAL,
  bat_soh_pct REAL,
  bat_cycles INTEGER,
  bat_cell_v_min REAL,
  bat_cell_v_max REAL,
  bat_status INTEGER,
  bat_alarm INTEGER,
  rtt_ms REAL
);
CREATE INDEX IF NOT EXISTS idx_inverter_ts ON inverter_samples (ts_ms);

-- MPPT string samples (SunSpec Model 160)
CREATE TABLE IF NOT EXISTS mppt_samples (
  sample_id INTEGER NOT NULL,     -- References inverter_samples.id
  ts_ms INTEGER NOT NULL,         -- UTC Unix epoch in milliseconds
  string_id INTEGER NOT NULL,     -- 1..N
  voltage_v REAL,
  current_a REAL,
  power_w REAL,
  state INTEGER,
  PRIMARY KEY (sample_id, string_id)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS idx_mppt_ts ON mppt_samples (ts_ms, string_id);

-- KSEM / smart meter samples (SunSpec Models 201-204)
CREATE TABLE IF NOT EXISTS ksem_samples (
  id INTEGER PRIMARY KEY,         -- Monotonic surrogate key (immune to clock jumps)
  ts_ms INTEGER NOT NULL,         -- UTC Unix epoch in milliseconds
  total_power_w REAL,             -- + grid import, - grid export
  voltage_ln_v REAL,
  voltage_ll_v REAL,
  total_current_a REAL,
  freq_hz REAL,
  total_va REAL,
  total_var REAL,
  total_pf REAL,
  total_exp_wh REAL,
  total_imp_wh REAL,
  l1_power_w REAL,
  l2_power_w REAL,
  l3_power_w REAL,
  l1_voltage_v REAL,
  l2_voltage_v REAL,
  l3_voltage_v REAL,
  l1_current_a REAL,
  l2_current_a REAL,
  l3_current_a REAL,
  l1_pf REAL,
  l2_pf REAL,
  l3_pf REAL,
  rtt_ms REAL
);
CREATE INDEX IF NOT EXISTS idx_ksem_ts ON ksem_samples (ts_ms);

-- Power-quality & system event recorder (raw pre-PT1 triggers + waveform trace)
CREATE TABLE IF NOT EXISTS events (
  id INTEGER PRIMARY KEY,         -- Monotonic surrogate key (FIFO eviction)
  event_uid TEXT UNIQUE NOT NULL, -- Idempotent upsert key
  start_ts_ms INTEGER NOT NULL,   -- UTC Unix epoch in milliseconds
  end_ts_ms INTEGER,              -- NULL while active
  duration_ms INTEGER NOT NULL DEFAULT 0,
  source TEXT NOT NULL,           -- 'ksem' | 'inverter'
  event_type TEXT NOT NULL,       -- 'over_voltage' | 'under_voltage' | ...
  channel TEXT NOT NULL,          -- 'L1' | 'L2' | 'L3' | 'grid' | 'cabinet' | ...
  severity TEXT NOT NULL,         -- 'warning' | 'critical'
  threshold REAL,
  trigger_value REAL,
  peak_value REAL,
  peak_ts_ms INTEGER,
  unit TEXT,                      -- 'V' | 'Hz' | '%' | '°C' | ''
  active INTEGER NOT NULL DEFAULT 1,
  trace_json TEXT                 -- Compact [[ts_ms, value], ...] pre-/post-trigger trace
);
CREATE INDEX IF NOT EXISTS idx_events_start ON events (start_ts_ms);

-- Permanent long-term rollups (unaffected by ring-buffer eviction & retention pruning)
CREATE TABLE IF NOT EXISTS hourly_summary (
  hour_key TEXT PRIMARY KEY,      -- Local 'YYYY-MM-DD HH'
  hour_ts_ms INTEGER NOT NULL,
  yield_wh REAL NOT NULL DEFAULT 0,
  import_wh REAL NOT NULL DEFAULT 0,
  export_wh REAL NOT NULL DEFAULT 0,
  inv_energy_min_wh REAL,
  inv_energy_max_wh REAL,
  imp_energy_min_wh REAL,
  imp_energy_max_wh REAL,
  exp_energy_min_wh REAL,
  exp_energy_max_wh REAL,
  peak_pv_w REAL,
  peak_load_w REAL,
  peak_import_w REAL,
  peak_export_w REAL,
  voltage_min_v REAL,
  voltage_max_v REAL,
  freq_min_hz REAL,
  freq_max_hz REAL,
  inv_samples INTEGER NOT NULL DEFAULT 0,
  ksem_samples INTEGER NOT NULL DEFAULT 0
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS idx_hourly_ts ON hourly_summary (hour_ts_ms);

CREATE TABLE IF NOT EXISTS daily_summary (
  day_key TEXT PRIMARY KEY,       -- Local 'YYYY-MM-DD'
  day_ts_ms INTEGER NOT NULL,
  yield_wh REAL NOT NULL DEFAULT 0,
  import_wh REAL NOT NULL DEFAULT 0,
  export_wh REAL NOT NULL DEFAULT 0,
  inv_energy_min_wh REAL,
  inv_energy_max_wh REAL,
  imp_energy_min_wh REAL,
  imp_energy_max_wh REAL,
  exp_energy_min_wh REAL,
  exp_energy_max_wh REAL,
  peak_pv_w REAL,
  peak_load_w REAL,
  peak_import_w REAL,
  peak_export_w REAL,
  voltage_min_v REAL,
  voltage_max_v REAL,
  freq_min_hz REAL,
  freq_max_hz REAL,
  inv_samples INTEGER NOT NULL DEFAULT 0,
  ksem_samples INTEGER NOT NULL DEFAULT 0
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS idx_daily_ts ON daily_summary (day_ts_ms);
```

### Notes

- **Timestamps**: `ts_ms` is the UTC Unix epoch timestamp in **milliseconds** across all sample tables (indexed via `idx_inverter_ts`, `idx_mppt_ts`, `idx_ksem_ts` for fast range queries).
- **Clock-jump resilience**: Because `ts_ms` is **not** the primary key, NTP backward steps, missing-RTC boots, or duplicate timestamps never overwrite existing rows or corrupt `mppt_samples` linkage. Ring-buffer eviction deletes strictly FIFO by monotonic `id` (`sample_id` for `mppt_samples`), so a bogus future timestamp cannot pin itself in the database while evicting newer valid rows. Existing `user_version = 1` databases are migrated atomically to `v2` on startup.
- **Sign conventions**: `ksem_samples.total_power_w` is positive for **grid import** and negative for **grid export**; `inverter_samples.bat_power_w` is positive when **charging** and negative when **discharging**.
- **Storage size & ring-buffer overflow**: Including the secondary `ts_ms` indexes, `--max-samples` defaults to `2000000` rows per table (≈ `1 GB`). The database operates as a strict FIFO ring buffer and automatically evicts the oldest-inserted entries from `inverter_samples` (including matching `mppt_samples` by `sample_id`) and independently from `ksem_samples`. At the default decimated write intervals (`2000 ms` KSEM / `5000 ms` inverter), `1 GB` holds ~**46 days** of KSEM data and ~**115 days** of inverter data.
- **Permanent rollups**: `hourly_summary` and `daily_summary` are updated incrementally inside the same write transaction and are **exempt** from both `--max-samples` FIFO eviction and `--retention-days` pruning, preserving monthly/yearly yield, grid import/export, autarky, peak PV/load, and voltage/frequency bounds across ring-buffer rotation.

### Automated Online SQLite Backups

KostalMonitor supports scheduled, WAL-safe online backups via `VACUUM INTO` running on a separate read-only connection (so active writes are never blocked). Backups are configured exclusively via `kostal_monitor.conf`, environment variables, or CLI flags (not via the web UI):

| CLI Flag | Config Key | Env Var | Default | Description |
|---|---|---|---|---|
| `--backup-dir <dir>` | `backup_dir` | `KOSTAL_BACKUP_DIR` | *(empty = disabled)* | Target directory for `kostal_monitor_backup_<YYYYMMDD_HHMMSS>.db` files |
| `--backup-interval-hours <h>` | `backup_interval_hours` | `KOSTAL_BACKUP_INTERVAL_HOURS` | `24` | Backup interval in hours (`0` = disabled) |
| `--backup-keep <n>` | `backup_keep` | `KOSTAL_BACKUP_KEEP` | `7` | Number of newest backup files to keep (`0` = unlimited) |

On Raspberry Pi under `systemd` hardening (`ProtectSystem=strict`), place `backup_dir` inside `ReadWritePaths` (e.g. `/var/lib/kostal-monitor/backups`) or add your custom directory to `ReadWritePaths=` in `kostal-monitor.service`. Backups are written to a `.tmp` file first and atomically renamed upon completion.

## Tests

```bash
make test
```

(Equivalent to running the Ada unit/simulator tests plus validating real emitted JSON payloads against [api/openapi.yaml](api/openapi.yaml).)

### API Contract-First Workflow

[api/openapi.yaml](api/openapi.yaml) is the single source of truth for REST and WebSocket (`/ws`) payload schemas — structured as a blueprint for independent backend and frontend repositories (see [api/README.md](api/README.md)):

```bash
make gen-api         # Regenerate frontend/src/api.generated.ts from api/openapi.yaml
make check-contract  # Verify both Ada JSON output and TS types match api/openapi.yaml
```

## Systemd Service & Raspberry Pi Install

For 64-bit **Raspberry Pi OS / Debian / Ubuntu (`aarch64` or `x86_64`)**, use the idempotent installer [deploy/install-rpi.sh](deploy/install-rpi.sh). It installs build dependencies, Node.js 22 LTS, Alire 2.1.1, a self-contained GNAT 14.2.1 toolchain inside `/opt/kostalMonitor/.alire`, builds both the React dashboard and the Ada release binary, creates `/etc/kostal_monitor.conf`, and enables the hardened `kostal-monitor.service` systemd unit.

### One-Line Install

```bash
curl -fsSL https://raw.githubusercontent.com/flottokarotto/kostalMonitor/master/deploy/install-rpi.sh \
  | sudo bash -s -- --inverter-host 192.168.1.50 --ksem-host 192.168.1.100
```

### From a Local Clone

```bash
sudo ./deploy/install-rpi.sh --inverter-host 192.168.1.50 --ksem-host 192.168.1.100
```

Re-running the script updates the repository, rebuilds, and restarts the service while preserving `/etc/kostal_monitor.conf` and `/var/lib/kostal-monitor/kostal_monitor.db`. For fast subsequent updates (skipping system package, Node.js, Alire, and toolchain setup checks), use:

```bash
sudo /opt/kostalMonitor/deploy/install-rpi.sh --update
```

Common options: `--http-port <port>`, `--install-dir <dir>`, `--data-dir <dir>`, `--skip-frontend`, `--update`, `--uninstall`.

The installed unit uses **`Type=notify` with `WatchdogSec=60`**: KostalMonitor sends `READY=1`, periodic `WATCHDOG=1` pings (only while the DB writer heartbeat is healthy), and `STOPPING=1` over `$NOTIFY_SOCKET` with zero external `libsystemd` dependency, allowing `systemd` to restart the service automatically if it ever hangs. It also grants `AmbientCapabilities=CAP_NET_BIND_SERVICE` so privileged ports such as `--http-port 80` (`http_port = 80` in `/etc/kostal_monitor.conf`) work without root privileges, provided no other web server occupies port `80`.

```bash
sudo systemctl status kostal-monitor
sudo systemctl restart kostal-monitor
journalctl -u kostal-monitor -f
```

### Installed Files & Directory Layout

| Path / Resource | Owner & Mode | Purpose & Rationale | On `--uninstall` |
|---|---|---|---|
| `/opt/kostalMonitor` (`--install-dir`) | `kostal:kostal` | Git checkout, release binary (`bin/kostal_monitor`), and built React dashboard (`web/dist/`). Placed under `/opt` (FHS add-on software) and read-only at runtime under `ProtectSystem=strict`. | Removed |
| `/opt/kostalMonitor/.alire` | `kostal:kostal` | Self-contained Alire cache and pinned `gnat_native=14.2.1` / `gprbuild=25.0.1` toolchain. Kept inside `/opt` so `libgnat-14.so` and `libgnarl-14.so` stay readable under `ProtectHome=true` without modifying any global toolchain. | Removed (with `/opt/kostalMonitor`) |
| `/var/lib/kostal-monitor` (`--data-dir`) | `kostal:kostal` (`0750`) | Persistent SQLite database (`kostal_monitor.db`, `-wal`, `-shm`). Follows FHS for mutable service state and is the **only** directory granted write access via `ReadWritePaths=`. | **Preserved** |
| `/etc/kostal_monitor.conf` | `root:kostal` (`0640`) | Runtime configuration (created from `kostal_monitor.conf.example` with SD-card-friendly `flush_interval_ms = 2000`; never overwritten on re-run). Owned by `root` so the daemon can read but not modify it. | **Preserved** |
| `/etc/systemd/system/kostal-monitor.service` | `root:root` (`0644`) | Hardened `systemd` unit (`User=kostal`, `NoNewPrivileges=true`, `PrivateTmp=true`, `ProtectSystem=strict`, `ProtectHome=true`). Standard path for locally installed services. | Removed |
| `/usr/local/bin/alr` | `root:root` (`0755`) | Alire `2.1.1` CLI (installed only if no `alr >= 2.0` is already present). Placed in `/usr/local/bin` for locally installed binaries outside APT. | Kept |
| System account `kostal:kostal` | `--system`, `/usr/sbin/nologin` | Dedicated unprivileged account isolating the daemon from interactive users and restricting write permissions to `--data-dir`. | Kept |
| APT packages (`git`, `curl`, `ca-certificates`, `unzip`, `make`, `build-essential`, `pkg-config`, `libssl-dev`, `xz-utils`, Node.js 22 LTS) | System | Build and runtime dependencies (Node.js 22 LTS from NodeSource is skipped if Node ≥ 20 is present or `--skip-frontend` is passed). | Kept |

> **Note:** Prebuilt Alire & GNAT 14 binaries require **64-bit** Raspberry Pi OS (`aarch64`). On boards with less than `1.5 GB` total RAM + swap, enable temporary swap before compiling.

Manual deployment files: [deploy/kostal-monitor.service](deploy/kostal-monitor.service) and [kostal_monitor.conf.example](kostal_monitor.conf.example).

## Note on GNAT 14

`aws=25.2.0` transitively depends on `libgpr=25.0.0` (via `gnatcoll~25.0.0`), which does not compile under GNAT 15/16 due to `time_t` runtime changes. Therefore `alire.toml` declares a project-local `gnat = "^14.0"` constraint without altering your global default compiler.

GNAT 16 support via `aws=27.0.0` is tracked in [alire-project/alire-index#2162](https://github.com/alire-project/alire-index/pull/2162). Once merged, `alire.toml` can switch to `aws = "^27.0.0"` and remove `gnat = "^14.0"` (the application itself uses portable standard `Ada.Calendar` / `Ada.Real_Time` with no C `time_t` binding).

## Disclaimer

This software is an unofficial, independent open-source project and is not affiliated with, endorsed by, sponsored by, or otherwise associated with KOSTAL Solar Electric GmbH, KOSTAL Industrie Elektrik GmbH, or the SunSpec Alliance. All referenced company, product, and service names are trademarks or registered trademarks of their respective owners and are used exclusively to identify compatible hardware and protocols.

KostalMonitor only performs read-only Modbus TCP queries against locally configured devices. It is provided "as is", without warranty of any kind, and is used at your own risk (see [LICENSE](LICENSE)).

## License

MIT License — see [LICENSE](LICENSE).
