#include <CoreAudio/CoreAudio.h>
typedef struct FCGain FCGain;
FCGain *FCGainNew(float level);
void FCGainFree(FCGain *gain);
void FCGainSet(FCGain *gain, float level);
int FCGainStatus(FCGain *gain);
OSStatus FCProcess(AudioDeviceID, const AudioTimeStamp *, const AudioBufferList *,
                   const AudioTimeStamp *, AudioBufferList *, const AudioTimeStamp *, void *);
OSStatus FCInstall(AudioDeviceID, FCGain *, AudioDeviceIOProcID *);
