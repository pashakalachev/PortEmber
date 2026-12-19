# PortEmber guide

[Back to the project](../README.md)

## What to look for

Click the server rack in the menu bar. The number counts listening processes, including those with multiple ports. The menu bar shows only the icon and optional process count. Open Activity to see CPU usage.

- Activity ranks 30 processes by CPU or memory. Search by process, model or PID for up to 60 matches. The top card shows CPU and GPU trends and fan speeds. Click the fan row for more detail. Expand a row to pin it to the top until collapsed. Processes outside the top CPU and memory groups may have limited detail.
- Servers groups TCP ports by process. Dev estimates development tools and databases. Apps contains other listeners. Select a column to sort or use Command-F to search the active group. Expand a row to see the working folder, uptime and all listening addresses. The browser shortcut assumes HTTP, or HTTPS on port 443.
- Recent lists fan increases and up to eight of the highest recorded peaks in the past ten minutes. Tap a peak to see its source, PID and resident memory at that moment. Peaks start at 50% of one core. A process missing from a scan is marked exited. This view also records macOS sleep, wake, appearance, power source and thermal-state changes observed while PortEmber is running. Events are correlated by time only. Sampling may miss brief changes or short-lived jobs.

Stop process requests termination of the entire selected process using SIGTERM. Unsaved work may be lost. PortEmber checks PID, birth time, owner, executable, working folder and sockets again. Other accounts and system paths under /System and /usr/libexec are read-only. A supervisor may restart a stopped process.

## Understanding fan activity

PortEmber reads actual fan speeds through AppleSMC and GPU counters through the Apple GPU driver when available. It never changes fan speeds. These interfaces vary across Macs and macOS versions. Unavailable readings appear as a dash or a message.

- A rise of at least 350 RPM in the fastest fan within 30 seconds creates an event in Recent. The time and CPU and GPU readings are from the onset. Nearby readings within 45 seconds are grouped to track peak RPM. Events expire after ten minutes or when the app quits.
- Fans are considered elevated at 450 RPM above a reported minimum. A rise, elevated fans or serious or critical thermal pressure prompts a search for likely contributors over the past minute. The estimate weighs recent bursts and sustained work. It can identify a process that has already exited. With steady speeds and normal thermal conditions, current load describes ongoing work only.
- An estimate cannot establish the cause. Per-process GPU counters can overlap, miss short-lived processes or be unavailable. Cooling can lag behind a workload. Other factors such as charging, ambient temperature, display activity and workloads split across many processes can prevent a clear attribution.

## Local models

Activity lists recognized model processes. Click a model to see its process details. PortEmber reads the alias or model filename from selected launch options. This works with the local llama.cpp servers and some MLX, vLLM and Ollama runners. A runner without a readable name may show only its runtime. Models embedded in other apps or selected after launch can be missed.

- GPU active and CPU active indicate measured process activity, which can include loading as well as inference.
- Loaded means PortEmber found a matching mapped model file. Some of its pages may be outside physical memory.
- Standby is inferred from idle sleep configuration, low resident memory and no matching file mapping. Idle means little measured work with unknown weight residency.
- Model detection makes no requests to the servers. PortEmber never sends prompts or wakes a model to check it.

## Measurements and login

Sampling runs locally every five seconds in the background. Use the gear to set the open refresh interval, menu bar count and Open at Login. The app uses `SMAppService.mainApp` for Open at Login. Keep it in its installed location. To remove it, turn off Open at Login, quit and move the app to Trash.

Mac CPU uses the ratio of busy ticks across all logical CPUs. Individual process CPU is the change in CPU time between samples, with 100% per logical core. Other accounts use macOS ps estimates that can cover a different time window. The first sample needs a follow-up for CPU deltas. Memory is resident bytes and can include shared pages. Server totals cover listening processes in the selected group. Thermal state is provided by macOS.

The monitor uses Darwin libproc for user processes and /bin/ps for system rows. It recognizes common executable names and selected runtime options locally. Project and launcher attribution may be incomplete or inferred. History lives only in memory. No full command lines or environment strings are saved. No UDP or network probes are used.
