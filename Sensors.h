#pragma once
#include <stdint.h>
typedef struct { double speed[4],min[4],max[4]; int count; } FanReadings;
FanReadings readFans(void);
