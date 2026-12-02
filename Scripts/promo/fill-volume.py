#!/usr/bin/env python3
"""Fills the runner's disk so the simulator reports a realistic free space (H2 check-in numbers).

    fill-volume.py fill <target-free-bytes> <file>   allocate a file until about target bytes stay free
    fill-volume.py free <file>                       delete it again

The space is really allocated (F_PREALLOCATE, no zeros written), so the reading is a real reading.
"""
import fcntl, os, struct, subprocess, sys

F_PREALLOCATE, F_ALLOCATEALL, F_PEOFPOSMODE = 42, 4, 3


def important():
    out = subprocess.run(["swift", os.path.join(os.path.dirname(__file__), "free-space.swift")],
                         capture_output=True, text=True).stdout
    print(out.strip(), flush=True)
    return int(out.split("important=")[1].split()[0])


def fill(target, path):
    st = os.statvfs(os.path.expanduser("~"))
    avail = st.f_bavail * st.f_frsize
    want = important() - target
    want = min(want, avail - 3_000_000_000)
    print(f"df available {avail}, allocating {want}", flush=True)
    if want <= 0:
        return
    with open(path, "wb") as f:
        done = 0
        while done < want:
            step = min(8_000_000_000, want - done)
            fst = struct.pack("IiqqQ", F_ALLOCATEALL, F_PEOFPOSMODE, 0, step, 0)
            try:
                fcntl.fcntl(f.fileno(), F_PREALLOCATE, fst)
            except OSError as e:
                print("preallocate failed:", e, flush=True)
                break
            done += step
            os.ftruncate(f.fileno(), done)
    left = important() - target
    st = os.statvfs(os.path.expanduser("~"))
    left = min(left, st.f_bavail * st.f_frsize - 3_000_000_000)
    if left > 1_500_000_000:
        print(f"preallocation did not take; writing {left} bytes of zeros", flush=True)
        chunk = bytes(1) * (64 << 20)
        with open(path, "ab") as f:
            written = 0
            while written < left:
                f.write(chunk)
                written += len(chunk)
            f.flush()
            os.fsync(f.fileno())
        important()


if sys.argv[1] == "fill":
    fill(int(sys.argv[2]), sys.argv[3])
else:
    try:
        os.remove(sys.argv[2])
    except FileNotFoundError:
        pass
    important()
