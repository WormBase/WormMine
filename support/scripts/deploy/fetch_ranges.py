#!/usr/bin/env python3
"""Writes a remote file to standard output in order, downloading it in parallel byte ranges.

usage: fetch_ranges.py URL [chunk_mb [workers [max_mb]]]

A single connection to ftp.ebi.ac.uk gives about 1 MB/s for a long download (13.7 GB protein2ipr.dat.gz takes 3.5 hours);
several range requests at once are several times faster. Chunks are held in memory (chunk_mb * (workers + 1) MB at most)
and written in order, so the output can be piped into gzip -dc without storing the file. max_mb stops after that many
MB (tests). Exit status 1 when a chunk cannot be fetched after retries or the byte count differs from Content-Length.
"""
import sys
import threading
import urllib.request
import time


def head_length(url):
    req = urllib.request.Request(url, method="HEAD")
    with urllib.request.urlopen(req, timeout=60) as r:
        return int(r.headers["Content-Length"])


def fetch(url, start, end, tries=8):
    last = None
    for attempt in range(tries):
        try:
            req = urllib.request.Request(url, headers={"Range": "bytes=%d-%d" % (start, end)})
            with urllib.request.urlopen(req, timeout=120) as r:
                data = r.read()
            if len(data) != end - start + 1:
                raise IOError("short read %d of %d" % (len(data), end - start + 1))
            return data
        except Exception as e:  # network errors: retry
            last = e
            time.sleep(min(60, 2 ** attempt))
    raise last


def main():
    url = sys.argv[1]
    chunk = int(sys.argv[2]) * 1024 * 1024 if len(sys.argv) > 2 else 128 * 1024 * 1024
    workers = int(sys.argv[3]) if len(sys.argv) > 3 else 6
    total = head_length(url)
    if len(sys.argv) > 4:
        total = min(total, int(sys.argv[4]) * 1024 * 1024)
    n = (total + chunk - 1) // chunk
    results = {}
    errors = []
    cond = threading.Condition()
    state = {"next": 0, "written": 0}

    def worker():
        while True:
            with cond:
                # do not run more than `workers` chunks ahead of the writer
                while state["next"] < n and state["next"] - state["written"] >= workers + 1 and not errors:
                    cond.wait()
                if errors or state["next"] >= n:
                    return
                i = state["next"]
                state["next"] += 1
            start = i * chunk
            end = min(total - 1, start + chunk - 1)
            try:
                data = fetch(url, start, end)
            except Exception as e:
                with cond:
                    errors.append(e)
                    cond.notify_all()
                return
            with cond:
                results[i] = data
                cond.notify_all()

    threads = [threading.Thread(target=worker, daemon=True) for _ in range(workers)]
    for t in threads:
        t.start()
    out = sys.stdout.buffer
    written = 0
    for i in range(n):
        with cond:
            while i not in results and not errors:
                cond.wait()
            if i not in results:
                sys.stderr.write("fetch_ranges: %s\n" % errors[0])
                sys.exit(1)
            data = results.pop(i)
            state["written"] = i + 1
            cond.notify_all()
        out.write(data)
        written += len(data)
    out.flush()
    if written != total:
        sys.stderr.write("fetch_ranges: wrote %d bytes, expected %d\n" % (written, total))
        sys.exit(1)


if __name__ == "__main__":
    main()
