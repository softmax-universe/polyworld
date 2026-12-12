"""Worker defaults shared by the LvD poster benchmarks."""

import os


def default_jobs():
    """Use the CPUs available to this process, including affinity limits."""
    if hasattr(os, "process_cpu_count"):
        available = os.process_cpu_count()
    elif hasattr(os, "sched_getaffinity"):
        available = len(os.sched_getaffinity(0))
    else:
        available = os.cpu_count()
    return available or 1
