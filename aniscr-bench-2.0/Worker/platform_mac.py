"""Darwin platform APIs shared by both player adapters."""
import ctypes
import json
import os
from pathlib import Path

from aniscr_bench.engine import ProcessSampler, RusageV0


class Native:
    def __init__(self, dylib):
        self.api = ctypes.CDLL(str(dylib))
        self.api.bench_window.argtypes = (ctypes.c_int,)
        self.api.bench_window.restype = ctypes.c_void_p
        self.api.bench_arrange.argtypes = (ctypes.c_int, *([ctypes.c_double] * 4))
        self.api.bench_arrange.restype = ctypes.c_int
        self.api.bench_terminate.argtypes = (ctypes.c_int,)
        self.api.bench_terminate.restype = ctypes.c_int
        self.libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
        self.libc.free.argtypes = (ctypes.c_void_p,)
        self.libc.free.restype = None

    def window(self, pid=0):
        pointer = self.api.bench_window(pid)
        try:
            return json.loads(ctypes.string_at(pointer))
        finally:
            self.libc.free(pointer)

    def arrange(self, pid, rectangle):
        return self.api.bench_arrange(pid, *rectangle)

    def terminate(self, pid):
        return bool(self.api.bench_terminate(pid))


class ResourceSampler(ProcessSampler):
    """Extend the frozen V0 sampler with fields from the same native read."""
    def __init__(self):
        super().__init__()
        self.read_native = self.read
        self.read = self.capture
        self.snapshot = None
        self.lib.proc_pidpath.argtypes = (ctypes.c_int, ctypes.c_void_p, ctypes.c_uint32)
        self.lib.proc_pidpath.restype = ctypes.c_int

    def capture(self, pid, version, buffer):
        result = self.read_native(pid, version, buffer)
        self.snapshot = RusageV0.from_buffer_copy(ctypes.string_at(buffer, ctypes.sizeof(RusageV0))) if result == 0 else None
        return result

    def sample(self, role, pid):
        self.snapshot = None
        resource = super().sample(role, pid)
        info = self.snapshot
        resource.update({
            f"{role}_user_time_s": self.seconds(info.user_time) if info is not None else None,
            f"{role}_system_time_s": self.seconds(info.system_time) if info is not None else None,
            f"{role}_footprint_bytes": info.phys_footprint if info is not None and info.phys_footprint else None,
            f"{role}_start_ticks": info.proc_start_abstime if info is not None else None,
            f"{role}_idle_wakeups": info.pkg_idle_wkups if info is not None else None,
            f"{role}_interrupt_wakeups": info.interrupt_wkups if info is not None else None,
        })
        return resource

    def seconds(self, ticks):
        return (ticks * self.timebase.numer // self.timebase.denom) / 1e9

    def executable(self, pid):
        buffer = ctypes.create_string_buffer(4096)
        if self.lib.proc_pidpath(pid, buffer, len(buffer)) > 0:
            return Path(os.fsdecode(buffer.value)).resolve()
        return None
