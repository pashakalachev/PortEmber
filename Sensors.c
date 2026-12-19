#include "Sensors.h"
#include <IOKit/IOKitLib.h>
#include <math.h>
#include <string.h>
#include <stdio.h>

// Read-only SMC protocol. Only key metadata and value reads are supported.
typedef struct {
    uint32_t key;
    struct { uint8_t major,minor,build,reserved; uint16_t release; } version;
    struct { uint16_t version,length; uint32_t cpu,gpu,mem; } limits;
    struct { uint32_t size,type; uint8_t flags; } info;
    uint8_t result,status,command;
    uint32_t argument;
    unsigned char data[32];
} Packet;
static uint32_t code(const char *s) {
    return ((uint32_t)s[0]<<24)|((uint32_t)s[1]<<16)|((uint32_t)s[2]<<8)|(uint32_t)s[3];
}
static double readKey(io_connect_t c, const char *key) {
    Packet req={0},reply={0};
    size_t len=sizeof reply;
    req.key=code(key); req.command=9;
    if(IOConnectCallStructMethod(c,2,&req,sizeof req,&reply,&len) || reply.result ||
       !reply.info.size || reply.info.size>32) return -1;
    req.info.size=reply.info.size; req.command=5;
    uint32_t type=reply.info.type;
    len=sizeof reply;
    if(IOConnectCallStructMethod(c,2,&req,sizeof req,&reply,&len) || reply.result) return -1;
    if(req.info.size==1) return reply.data[0];
    if(req.info.size==4 && type==code("flt ")) {
        float v; memcpy(&v,reply.data,4);
        return isfinite(v) && v>=0 && v<20000 ? v : -1;
    }
    if(req.info.size==2 && type==code("fpe2")) return ((reply.data[0]<<8)|reply.data[1])/4.0;
    return -1;
}
FanReadings readFans(void) {
    FanReadings f={0};
    io_service_t smc=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSMC"));
    if (!smc) return f;
    io_connect_t c=0;
    kern_return_t result=IOServiceOpen(smc,mach_task_self(),0,&c);
    IOObjectRelease(smc);
    if(result!=KERN_SUCCESS) return f;
    int count=(int)readKey(c,"FNum");
    if(count>0 && count<=4) {
        for(int i=0;i<count;i++){
            char key[5]="F0Ac"; key[1]='0'+i;
            double speed=readKey(c,key);
            if(speed<0) continue;
            int j=f.count++;
            f.speed[j]=speed;
            key[2]='M'; key[3]='n'; f.min[j]=readKey(c,key);
            key[3]='x'; f.max[j]=readKey(c,key);
        }
    }
    IOServiceClose(c);
    return f;
}
