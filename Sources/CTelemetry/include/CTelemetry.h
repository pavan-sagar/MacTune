#ifndef CTELEMETRY_H
#define CTELEMETRY_H

#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Cumulative CPU tick counters, summed across every logical core. */
typedef struct {
    uint64_t user_ticks;
    uint64_t system_ticks;
    uint64_t idle_ticks;
    uint64_t nice_ticks;
} MTCpuTicks;

/* A point-in-time view of physical memory, swap and load average. */
typedef struct {
    uint64_t total_bytes;
    uint64_t free_bytes;
    uint64_t active_bytes;
    uint64_t inactive_bytes;
    uint64_t wired_bytes;
    uint64_t compressed_bytes;
    uint64_t purgeable_bytes;
    uint64_t speculative_bytes;
    uint64_t app_bytes;
    uint64_t cached_bytes;

    uint64_t swap_total_bytes;
    uint64_t swap_used_bytes;

    /* 1 = normal, 2 = warning, 4 = critical (kern.memorystatus_vm_pressure_level) */
    int32_t pressure_level;

    double load1;
    double load5;
    double load15;
} MTMemoryStats;

typedef struct {
    int32_t pid;
    int32_t ppid;
    uint32_t uid;
    int32_t threads;

    /* Cumulative CPU time in nanoseconds (user + system). */
    uint64_t cpu_time_ns;
    /* Mach absolute time when the process started, used to detect pid reuse. */
    uint64_t start_abstime;

    uint64_t resident_bytes;

    char name[64];
    char path[512];
} MTProcess;

/* Returns 0 on success. */
int mt_cpu_ticks(MTCpuTicks *out);

/* Returns 0 on success. */
int mt_memory_stats(MTMemoryStats *out);

/*
 * Fills up to `capacity` entries and returns the number written, or -1 on error.
 * Callers should treat the return value 0 as "no processes visible", which is
 * normal when running unprivileged against other users' processes.
 */
int mt_process_snapshot(MTProcess *buffer, int capacity);

/* Fills one entry. Returns 1 when found, 0 when the process is gone. */
int mt_process_info(int32_t pid, MTProcess *out);

/* Number of logical CPUs. */
int mt_logical_cpu_count(void);

#ifdef __cplusplus
}
#endif

#endif /* CTELEMETRY_H */
