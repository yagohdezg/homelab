import json
import os
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer


PORT = int(os.environ.get("PORT", "9116"))
BIND = os.environ.get("BIND", "127.0.0.1")
INTERVAL_MS = int(os.environ.get("INTERVAL_MS", "2000"))

state_lock = threading.Lock()
latest_sample = None
latest_sample_ts = 0.0


def escape_label(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def reader_loop() -> None:
    global latest_sample, latest_sample_ts
    decoder = json.JSONDecoder()
    while True:
        proc = None
        try:
            proc = subprocess.Popen(
                ["intel_gpu_top", "-J", "-s", str(INTERVAL_MS)],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                bufsize=1,
            )
            buf = ""
            assert proc.stdout is not None
            for line in proc.stdout:
                buf += line
                while True:
                    idx = buf.find("{")
                    if idx == -1:
                        buf = ""
                        break
                    if idx > 0:
                        buf = buf[idx:]
                    try:
                        obj, end = decoder.raw_decode(buf)
                    except json.JSONDecodeError:
                        break
                    buf = buf[end:]
                    if isinstance(obj, dict):
                        with state_lock:
                            latest_sample = obj
                            latest_sample_ts = time.time()
        except Exception:
            pass
        finally:
            if proc is not None:
                try:
                    proc.terminate()
                    proc.wait(timeout=5)
                except Exception:
                    try:
                        proc.kill()
                    except Exception:
                        pass
        time.sleep(5)


def render_metrics() -> str:
    now = time.time()
    with state_lock:
        sample = latest_sample
        ts = latest_sample_ts

    fresh = sample is not None and (now - ts) < max(15.0, INTERVAL_MS / 1000.0 * 5)
    lines = [
        "# HELP intel_gpu_exporter_up Whether recent intel_gpu_top samples are available.",
        "# TYPE intel_gpu_exporter_up gauge",
        f"intel_gpu_exporter_up {1 if fresh else 0}",
    ]
    if not fresh or not isinstance(sample, dict):
        return "\n".join(lines) + "\n"

    freq = sample.get("frequency")
    if isinstance(freq, dict):
        lines.append("# HELP intel_gpu_frequency_mhz Intel iGPU frequency in MHz.")
        lines.append("# TYPE intel_gpu_frequency_mhz gauge")
        for key in ("actual", "requested"):
            val = freq.get(key)
            if isinstance(val, (int, float)):
                lines.append(f'intel_gpu_frequency_mhz{{type="{key}"}} {val}')

    power = sample.get("power")
    if isinstance(power, dict):
        lines.append("# HELP intel_gpu_power_watts Intel iGPU and package power in Watts.")
        lines.append("# TYPE intel_gpu_power_watts gauge")
        for key, val in power.items():
            if key == "unit":
                continue
            if isinstance(val, (int, float)):
                lines.append(f'intel_gpu_power_watts{{domain="{escape_label(key.lower())}"}} {val}')

    engines = sample.get("engines")
    if isinstance(engines, dict):
        lines.append("# HELP intel_gpu_engine_busy_percent Intel iGPU engine utilization percentage.")
        lines.append("# TYPE intel_gpu_engine_busy_percent gauge")
        for eng_name, eng_data in engines.items():
            if isinstance(eng_data, dict):
                busy = eng_data.get("busy")
                if isinstance(busy, (int, float)):
                    lines.append(f'intel_gpu_engine_busy_percent{{engine="{escape_label(eng_name)}"}} {busy}')

    return "\n".join(lines) + "\n"


class MetricsHandler(BaseHTTPRequestHandler):
    def do_GET(self) -> None:
        if self.path not in ("/metrics", "/"):
            self.send_response(404)
            self.end_headers()
            return
        body = render_metrics().encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format: str, *args) -> None:
        return


def main() -> None:
    t = threading.Thread(target=reader_loop, daemon=True)
    t.start()
    server = HTTPServer((BIND, PORT), MetricsHandler)
    server.serve_forever()


if __name__ == "__main__":
    main()
