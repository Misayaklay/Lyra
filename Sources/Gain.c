#include "Gain.h"
#include <stdlib.h>
#include <stdatomic.h>
#include <string.h>

// The render thread never allocates, locks, calls AppKit or retains audio.
struct FCGain { _Atomic(float) target; atomic_int status; float current; };
FCGain *FCGainNew(float level) {
    FCGain *g = calloc(1,sizeof(*g));
    if (g) {
        atomic_init(&g->target,level);
        atomic_init(&g->status,0);
        g->current = level;
    }
    return g;
}
void FCGainFree(FCGain *g) { free(g); }
void FCGainSet(FCGain *g,float level) { atomic_store(&g->target,level); }
int FCGainStatus(FCGain *g) { return atomic_load(&g->status); }

OSStatus FCProcess(AudioDeviceID device, const AudioTimeStamp *now, const AudioBufferList *in,
                   const AudioTimeStamp *inputTime, AudioBufferList *out, const AudioTimeStamp *outputTime, void *ctx) {
    FCGain *g = ctx;
    if (!out || !g) return noErr;
    for (UInt32 i=0;i<out->mNumberBuffers;++i) {
        AudioBuffer b = out->mBuffers[i];
        if (b.mData) memset(b.mData,0,b.mDataByteSize);
    }
    if (!in || !in->mNumberBuffers || !out->mNumberBuffers) return noErr;
    if (in->mNumberBuffers != 1 || out->mNumberBuffers != 1) {
        atomic_store(&g->status,-1);
        return noErr;
    }
    const AudioBuffer *src = &in->mBuffers[0];
    AudioBuffer *dst = &out->mBuffers[0];
    if (src->mNumberChannels != 2 || dst->mNumberChannels != 2) {
        atomic_store(&g->status,-1);
        return noErr;
    }
    if (!src->mData || !dst->mData) return noErr;
    const float *s = src->mData;
    float *d = dst->mData;
    UInt32 frames = (src->mDataByteSize < dst->mDataByteSize ? src->mDataByteSize : dst->mDataByteSize)/(2*sizeof(float));
    if (!frames) return noErr;
    float target = atomic_load(&g->target);
    float step = (target - g->current)/frames;
    for (UInt32 i=0;i<frames;++i) {
        float gain = g->current + (i+1)*step;
        d[2*i] = s[2*i]*gain;
        d[2*i+1] = s[2*i+1]*gain;
    }
    g->current = target;
    atomic_store(&g->status,1);
    return noErr;
}
OSStatus FCInstall(AudioDeviceID device, FCGain *g, AudioDeviceIOProcID *proc) {
    // Refuse ambiguous aggregates before starting IO.
    AudioObjectPropertyAddress addr = {kAudioDevicePropertyStreams,kAudioDevicePropertyScopeInput,0};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(device,&addr,0,NULL,&size) || size != sizeof(AudioStreamID))
        return kAudioHardwareUnsupportedOperationError;
    addr.mScope = kAudioDevicePropertyScopeOutput;
    if (AudioObjectGetPropertyDataSize(device,&addr,0,NULL,&size) || size != sizeof(AudioStreamID))
        return kAudioHardwareUnsupportedOperationError;
    return AudioDeviceCreateIOProcID(device, FCProcess, g, proc);
}
