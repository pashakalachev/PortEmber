#pragma once
#include <stdint.h>
#include <sys/types.h>
typedef struct {
    uint64_t birth, memory;
    double cpuTime;
    pid_t parent;
    uid_t owner;
    char name[64], executable[4096], directory[1024], runtime[32];
} PSInfo;
typedef struct { char host[64]; int port; } PSEndpoint;
int ps_processes(pid_t **out);
int ps_endpoints(pid_t pid, PSEndpoint **out);
int ps_info(pid_t pid, PSInfo *out);
pid_t ps_parent(pid_t pid, char *name, int length);

typedef struct {
    pid_t pid, parent;
    uid_t owner;
    uint64_t birth, memory;
    double seconds;
    char name[64];
} PSUsage;
typedef struct { uint32_t user, nice, system, idle; } PSTicks;
int ps_activity(PSUsage **out, PSTicks *ticks);
int ps_power(void);
#include "Sensors.h"
typedef struct { char label[180], file[256], runtime[32]; int sleep, mapped; } ModelInfo;
int ps_model(pid_t pid, ModelInfo *out);
