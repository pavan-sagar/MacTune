#include "CTelemetry.h"

#include <libproc.h>
#include <mach/host_info.h>
#include <mach/mach.h>
#include <mach/mach_host.h>
#include <mach/processor_info.h>
#include <mach/vm_statistics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <sys/types.h>
#include <unistd.h>

int mt_logical_cpu_count(void) {
    int count = 0;
    size_t len = sizeof(count);
    if (sysctlbyname("hw.logicalcpu", &count, &len, NULL, 0) != 0) {
        return 1;
    }
    return count > 0 ? count : 1;
}

int mt_cpu_ticks(MTCpuTicks *out) {
    if (out == NULL) {
        return -1;
    }
    memset(out, 0, sizeof(*out));

    natural_t cpu_count = 0;
    processor_info_array_t info = NULL;
    mach_msg_type_number_t info_count = 0;

    kern_return_t kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                                           &cpu_count, &info, &info_count);
    if (kr != KERN_SUCCESS || info == NULL) {
        return -1;
    }

    processor_cpu_load_info_t load = (processor_cpu_load_info_t)info;
    for (natural_t i = 0; i < cpu_count; i++) {
        out->user_ticks += load[i].cpu_ticks[CPU_STATE_USER];
        out->system_ticks += load[i].cpu_ticks[CPU_STATE_SYSTEM];
        out->idle_ticks += load[i].cpu_ticks[CPU_STATE_IDLE];
        out->nice_ticks += load[i].cpu_ticks[CPU_STATE_NICE];
    }

    vm_deallocate(mach_task_self(), (vm_address_t)info,
                  info_count * sizeof(integer_t));
    return 0;
}

int mt_memory_stats(MTMemoryStats *out) {
    if (out == NULL) {
        return -1;
    }
    memset(out, 0, sizeof(*out));

    mach_port_t host = mach_host_self();
    vm_size_t page_size = 0;
    if (host_page_size(host, &page_size) != KERN_SUCCESS) {
        page_size = 4096;
    }

    vm_statistics64_data_t vm;
    memset(&vm, 0, sizeof(vm));
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    kern_return_t kr = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count);
    if (kr != KERN_SUCCESS) {
        return -1;
    }

    uint64_t page = (uint64_t)page_size;
    out->free_bytes = (uint64_t)vm.free_count * page;
    out->active_bytes = (uint64_t)vm.active_count * page;
    out->inactive_bytes = (uint64_t)vm.inactive_count * page;
    out->wired_bytes = (uint64_t)vm.wire_count * page;
    out->compressed_bytes = (uint64_t)vm.compressor_page_count * page;
    out->purgeable_bytes = (uint64_t)vm.purgeable_count * page;
    out->speculative_bytes = (uint64_t)vm.speculative_count * page;
    out->cached_bytes = (uint64_t)(vm.external_page_count + vm.purgeable_count) * page;

    uint64_t internal_pages = (uint64_t)vm.internal_page_count;
    uint64_t purgeable_pages = (uint64_t)vm.purgeable_count;
    out->app_bytes = (internal_pages > purgeable_pages ? internal_pages - purgeable_pages : 0) * page;

    uint64_t total = 0;
    size_t total_len = sizeof(total);
    if (sysctlbyname("hw.memsize", &total, &total_len, NULL, 0) == 0) {
        out->total_bytes = total;
    }

    struct xsw_usage swap;
    memset(&swap, 0, sizeof(swap));
    size_t swap_len = sizeof(swap);
    if (sysctlbyname("vm.swapusage", &swap, &swap_len, NULL, 0) == 0) {
        out->swap_total_bytes = swap.xsu_total;
        out->swap_used_bytes = swap.xsu_used;
    }

    int level = 1;
    size_t level_len = sizeof(level);
    if (sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &level_len, NULL, 0) != 0) {
        level = 1;
    }
    out->pressure_level = level;

    double loads[3] = {0, 0, 0};
    if (getloadavg(loads, 3) == 3) {
        out->load1 = loads[0];
        out->load5 = loads[1];
        out->load15 = loads[2];
    }

    return 0;
}

static void mt_copy_string(char *dst, size_t capacity, const char *src) {
    if (dst == NULL || capacity == 0) {
        return;
    }
    if (src == NULL) {
        dst[0] = '\0';
        return;
    }
    strncpy(dst, src, capacity - 1);
    dst[capacity - 1] = '\0';
}

int mt_process_info(int32_t pid, MTProcess *out) {
    if (out == NULL || pid < 0) {
        return 0;
    }

    struct rusage_info_v2 usage;
    memset(&usage, 0, sizeof(usage));
    int usage_ok = proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&usage) == 0;

    struct proc_taskinfo task;
    memset(&task, 0, sizeof(task));
    int task_ok = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, sizeof(task)) > 0;

    if (!usage_ok && !task_ok) {
        return 0;
    }

    struct proc_bsdinfo bsd;
    memset(&bsd, 0, sizeof(bsd));
    int bsd_ok = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, sizeof(bsd)) > 0;

    char path[PROC_PIDPATHINFO_MAXSIZE];
    memset(path, 0, sizeof(path));
    int path_len = proc_pidpath(pid, path, sizeof(path));

    memset(out, 0, sizeof(*out));
    out->pid = pid;
    out->ppid = bsd_ok ? (int32_t)bsd.pbi_ppid : 0;
    out->uid = bsd_ok ? bsd.pbi_uid : (uint32_t)getuid();
    out->threads = task_ok ? task.pti_threadnum : 0;
    out->cpu_time_ns = usage_ok ? (usage.ri_user_time + usage.ri_system_time) : 0;
    out->start_abstime = usage_ok ? usage.ri_proc_start_abstime : 0;
    out->resident_bytes = task_ok ? task.pti_resident_size : 0;

    if (bsd_ok && bsd.pbi_name[0] != '\0') {
        mt_copy_string(out->name, sizeof(out->name), bsd.pbi_name);
    } else if (bsd_ok) {
        mt_copy_string(out->name, sizeof(out->name), bsd.pbi_comm);
    } else {
        char fallback[32];
        snprintf(fallback, sizeof(fallback), "pid %d", pid);
        mt_copy_string(out->name, sizeof(out->name),
                       pid == 0 ? "kernel_task" : fallback);
    }

    if (path_len > 0) {
        mt_copy_string(out->path, sizeof(out->path), path);
    } else {
        mt_copy_string(out->path, sizeof(out->path), out->name);
    }

    return 1;
}

int mt_process_snapshot(MTProcess *buffer, int capacity) {
    if (buffer == NULL || capacity <= 0) {
        return -1;
    }

    int pid_count = proc_listallpids(NULL, 0);
    if (pid_count <= 0) {
        pid_count = 8192;
    }
    if (pid_count > 32768) {
        pid_count = 32768;
    }

    pid_t *pids = (pid_t *)calloc((size_t)pid_count + 32, sizeof(pid_t));
    if (pids == NULL) {
        return -1;
    }

    pid_count = proc_listallpids(pids, (int)((pid_count + 32) * sizeof(pid_t)));
    if (pid_count <= 0) {
        free(pids);
        return 0;
    }

    int written = 0;
    for (int i = 0; i < pid_count && written < capacity; i++) {
        pid_t pid = pids[i];
        if (pid < 0) {
            continue;
        }
        /* mt_process_info skips processes this process may not inspect. */
        if (mt_process_info(pid, &buffer[written])) {
            written++;
        }
    }

    free(pids);
    return written;
}
