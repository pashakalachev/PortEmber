#include "Probe.h"
#include <libproc.h>
#include <sys/sysctl.h>
#include <arpa/inet.h>
#include <mach/mach_time.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

int ps_processes(pid_t **out) {
    int count=proc_listallpids(NULL,0);
    if (count<=0) return -1;
    int cap=count+256;
    *out=calloc(cap,sizeof(pid_t));
    return *out ? proc_listallpids(*out,cap*sizeof(pid_t)) : -1;
}
int ps_endpoints(pid_t pid, PSEndpoint **out) {
    int size=proc_pidinfo(pid,PROC_PIDLISTFDS,0,NULL,0);
    if (size<=0) return 0;
    size+=32*sizeof(struct proc_fdinfo);
    struct proc_fdinfo *fds=malloc(size);
    if (!fds) return 0;
    int bytes=proc_pidinfo(pid,PROC_PIDLISTFDS,0,fds,size);
    int n=0,cap=0;
    for (int i=0;i<bytes/(int)sizeof(*fds);i++) {
        if (fds[i].proc_fdtype!=PROX_FDTYPE_SOCKET) continue;
        struct socket_fdinfo s;
        if (proc_pidfdinfo(pid,fds[i].proc_fd,PROC_PIDFDSOCKETINFO,&s,sizeof s)!=sizeof s ||
            s.psi.soi_kind!=SOCKINFO_TCP || s.psi.soi_proto.pri_tcp.tcpsi_state!=TSI_S_LISTEN) continue;
        struct in_sockinfo *ip=&s.psi.soi_proto.pri_tcp.tcpsi_ini;
        if (n>=cap) {
            cap+=8;
            void *next=realloc(*out,cap*sizeof(PSEndpoint));
            if (!next) break;
            *out=next;
        }
        PSEndpoint *e=&(*out)[n];
        int family=s.psi.soi_family;
        if (family!=AF_INET && family!=AF_INET6) continue;
        const void *addr=family==AF_INET ? (void*)&ip->insi_laddr.ina_46.i46a_addr4 : (void*)&ip->insi_laddr.ina_6;
        if (!inet_ntop(family,addr,e->host,sizeof e->host)) continue;
        e->port=ntohs((uint16_t)ip->insi_lport);
        if (e->port>0) n++;
    }
    free(fds);
    return n;
}
pid_t ps_parent(pid_t pid, char *name, int length) {
    struct proc_bsdinfo b;
    if (proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&b,sizeof b)!=sizeof b) return 0;
    strlcpy(name,b.pbi_name[0]?b.pbi_name:b.pbi_comm,length);
    return b.pbi_ppid;
}
// Use only the argument strings identifying the runtime. Never expose arguments or environment.
static void runtime(pid_t pid, char *out, size_t length) {
    int mib[]={CTL_KERN,KERN_PROCARGS2,pid};
    char buf[65536]; size_t size=sizeof buf;
    if (sysctl(mib,3,buf,&size,NULL,0)!=0 || size<=sizeof(int)) return;
    int argc=0; memcpy(&argc,buf,sizeof argc);
    char *end=buf+size,*p=buf+sizeof argc;
    while (p<end && *p) p++;
    while (p<end && !*p) p++;
    int colmap=0, gpuFlag=0;
    for (int i=0;i<argc && i<128 && p<end;i++) {
        size_t len=strnlen(p,end-p);
        if (len>=end-p) break;
        const char *s=strrchr(p,'/'); s=s?s+1:p;
        if (i==0 && !strcmp(s,"colmap")) colmap=1;
        if (colmap) {
            if (i==1) {
                if (strstr(p,"match")) strlcpy(out,"Feature matching",length);
                else if (strstr(p,"mapper")) strlcpy(out,"3D mapping",length);
                else if (strstr(p,"extract")) strlcpy(out,"Feature extraction",length);
                else strlcpy(out,"3D reconstruction",length);
            }
            if (gpuFlag && (!strcmp(p,"0") || !strcmp(p,"false"))) strlcat(out," · CPU only",length);
            gpuFlag=(strstr(p,".use_gpu")!=NULL);
            p+=len+1;
            continue;
        }
        if (i>=6) break;
        const char *label=NULL;
        if (!strncmp(s,"next-server",11)||!strcmp(s,"next")) label="Next.js";
        else if (!strcmp(s,"vite")||!strcmp(s,"vite.js")) label="Vite";
        else if (!strcmp(s,"nuxt")) label="Nuxt";
        else if (!strcmp(s,"astro")) label="Astro";
        else if (!strcmp(s,"uvicorn")) label="Uvicorn";
        else if (!strcmp(s,"http.server")) label="Python HTTP";
        else if (!strcmp(s,"webpack-dev-server")) label="Webpack";
        else if (!strcmp(s,"flask")) label="Flask";
        if (label) { strlcpy(out,label,length); break; }
        p+=len+1;
    }
}
int ps_info(pid_t pid, PSInfo *out) {
    struct proc_taskallinfo a;
    if (proc_pidinfo(pid,PROC_PIDTASKALLINFO,0,&a,sizeof a)!=sizeof a) return 0;
    memset(out,0,sizeof *out);
    out->owner=a.pbsd.pbi_uid;
    out->birth=a.pbsd.pbi_start_tvsec*1000000ULL+a.pbsd.pbi_start_tvusec;
    out->parent=a.pbsd.pbi_ppid;
    out->memory=a.ptinfo.pti_resident_size;
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    out->cpuTime=(a.ptinfo.pti_total_user+a.ptinfo.pti_total_system)*1e-9*scale.numer/scale.denom;
    strlcpy(out->name,a.pbsd.pbi_name[0]?a.pbsd.pbi_name:a.pbsd.pbi_comm,sizeof out->name);
    proc_pidpath(pid,out->executable,sizeof out->executable);
    struct proc_vnodepathinfo paths;
    if (proc_pidinfo(pid,PROC_PIDVNODEPATHINFO,0,&paths,sizeof paths)==sizeof paths)
        strlcpy(out->directory,paths.pvi_cdir.vip_path,sizeof out->directory);
    if (!strcmp(out->name,"colmap") || !strcmp(out->name,"node") || !strncasecmp(out->name,"python",6) ||
        !strcmp(out->name,"bun") || !strcmp(out->name,"deno")) runtime(pid,out->runtime,sizeof out->runtime);
    return 1;
}

#include <mach/mach.h>
int ps_activity(PSUsage **out, PSTicks *ticks) {
    host_cpu_load_info_data_t info;
    mach_msg_type_number_t count=HOST_CPU_LOAD_INFO_COUNT;
    mach_port_t host=mach_host_self();
    kern_return_t ok=host_statistics(host,HOST_CPU_LOAD_INFO,(host_info_t)&info,&count);
    mach_port_deallocate(mach_task_self(),host);
    if (ok!=KERN_SUCCESS) return -1;
    ticks->user=info.cpu_ticks[CPU_STATE_USER];
    ticks->system=info.cpu_ticks[CPU_STATE_SYSTEM];
    ticks->nice=info.cpu_ticks[CPU_STATE_NICE];
    ticks->idle=info.cpu_ticks[CPU_STATE_IDLE];
    pid_t *pids=NULL;
    int n=ps_processes(&pids);
    if (n<=0) { free(pids); return -1; }
    *out=calloc(n,sizeof(PSUsage));
    if (!*out) { free(pids); return -1; }
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    int j=0;
    for (int i=0;i<n;i++) {
        struct proc_taskallinfo a;
        if (pids[i]<=0 || proc_pidinfo(pids[i],PROC_PIDTASKALLINFO,0,&a,sizeof a)!=sizeof a) continue;
        PSUsage *r=&(*out)[j++];
        r->pid=pids[i]; r->parent=a.pbsd.pbi_ppid; r->owner=a.pbsd.pbi_uid;
        r->birth=a.pbsd.pbi_start_tvsec*1000000ULL+a.pbsd.pbi_start_tvusec;
        r->memory=a.ptinfo.pti_resident_size;
        r->seconds=(a.ptinfo.pti_total_user+a.ptinfo.pti_total_system)*1e-9*scale.numer/scale.denom;
        strlcpy(r->name,a.pbsd.pbi_name[0]?a.pbsd.pbi_name:a.pbsd.pbi_comm,sizeof r->name);
    }
    free(pids);
    return j;
}
#include <IOKit/ps/IOPowerSources.h>
#include <IOKit/ps/IOPSKeys.h>
int ps_power(void) {
    CFTypeRef info=IOPSCopyPowerSourcesInfo();
    if (!info) return 0;
    CFStringRef p=IOPSGetProvidingPowerSourceType(info);
    int result=!p ? 0 : CFEqual(p,CFSTR(kIOPSACPowerValue)) ? 1 : CFEqual(p,CFSTR(kIOPSBatteryPowerValue)) ? 2 : 0;
    CFRelease(info);
    return result;
}

// Keep only model-identifying options. Never return argv, prompts, keys or environment.
int ps_model(pid_t pid, ModelInfo *out) {
    memset(out,0,sizeof *out);
    char name[128]={0};
    if(!proc_name(pid,name,sizeof name)) return 0;
    int llama=!strncmp(name,"llama-server",12) || !strcmp(name,"llama-cli") || !strcmp(name,"llama-completion");
    int mlx=!strncmp(name,"mlx_lm",6) || !strncmp(name,"mlx-vlm",7);
    int vllm=!strcmp(name,"vllm");
    int python=!strncasecmp(name,"python",6);
    int ollama=!strcmp(name,"ollama");
    if (!llama && !mlx && !vllm && !python && !ollama) return 0;
    int mib[]={CTL_KERN,KERN_PROCARGS2,pid};
    char buf[65536]; size_t size=sizeof buf;
    if(sysctl(mib,3,buf,&size,NULL,0) || size<=sizeof(int)) return 0;
    int argc; memcpy(&argc,buf,sizeof argc);
    char *p=buf+sizeof argc,*end=buf+size;
    while(p<end && *p) p++;
    while(p<end && !*p) p++;
    int flag=0, runner=0;
    for(int i=0;i<argc && i<256 && p<end;i++){
        size_t len=strnlen(p,end-p);
        if (len>=end-p) break;
        char *arg=p; p+=len+1;
        char *base=strrchr(arg,'/'); base=base?base+1:arg;
        if(i<5 && python) {
            if(!strncmp(base,"mlx_lm.",7) || !strncmp(base,"mlx_vlm.",8)) mlx=1;
            else if(!strncmp(base,"vllm.",5) || !strcmp(base,"vllm")) vllm=1;
            else if(!strcmp(base,"llama_cpp.server")) llama=1;
        }
        if(i==1 && ollama && !strcmp(arg,"runner")) runner=1;
        if (!flag) {
            if(vllm && !strcmp(arg,"serve")) { flag=2; continue; }
            if(*arg!='-') continue;
            char *value=strchr(arg,'=');
            if(value) *value++=0;
            if(!strcmp(arg,"--alias") || !strcmp(arg,"-a") || !strcmp(arg,"--served-model-name")) flag=1;
            else if(!strcmp(arg,"--model") || !strcmp(arg,"-m") || !strcmp(arg,"--hf-repo") || !strcmp(arg,"-hf")) flag=2;
            else if(!strcmp(arg,"--sleep-idle-seconds")) flag=3;
            if(!flag || !value) continue;
            arg=value;
        }
        if(arg[0]!='-') {
            char *s=strrchr(arg,'/'); s=s?s+1:arg;
            if(flag==1 && !strstr(s,"://")) strlcpy(out->label,s,sizeof out->label);
            if(flag==2 && !strstr(s,"sha256-")) strlcpy(out->file,s,sizeof out->file);
            if(flag==3) out->sleep=atoi(arg)>0;
        }
        flag=0;
    }
    if(!llama && !mlx && !vllm && !runner) return 0;
    strlcpy(out->runtime,llama?"llama.cpp":mlx?"MLX":vllm?"vLLM":"Ollama",sizeof out->runtime);
    if(!out->label[0] && !out->file[0] && !runner) return 0;
    // A mapped GGUF confirms that the weights are in the process address space.
    if (llama && out->file[0]) {
        uint64_t address=0;
        struct proc_regionwithpathinfo r;
        for(int i=0;i<2048;i++) {
            if(proc_pidinfo(pid,PROC_PIDREGIONPATHINFO,address,&r,sizeof r)!=sizeof r) break;
            const char *file=strrchr(r.prp_vip.vip_path,'/');
            if(file && !strcmp(file+1,out->file)) {out->mapped=1;break;}
            uint64_t next=r.prp_prinfo.pri_address+r.prp_prinfo.pri_size;
            if(next<=address) break;
            address=next;
        }
    }
    return 1;
}
