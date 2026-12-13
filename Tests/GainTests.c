#include "../Sources/Gain.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    float signal[] = {1,-1,.5,-.5}, result[4];
    AudioBufferList in = {1, {{2,sizeof(signal),signal}}};
    AudioBufferList out = {1, {{2,sizeof(result),result}}};
    FCGain *a = FCGainNew(.25f), *b = FCGainNew(1);
    FCProcess(0,NULL,&in,NULL,&out,NULL,a);
    for(int i=0;i<4;i++) assert(result[i]==signal[i]*.25f);
    FCGainSet(a,0);
    FCProcess(0,NULL,&in,NULL,&out,NULL,a);
    assert(result[0]==.125f && result[3]==0);
    FCProcess(0,NULL,&in,NULL,&out,NULL,a);
    for(int i=0;i<4;i++) assert(result[i]==0);
    FCProcess(0,NULL,&in,NULL,&out,NULL,b);
    for(int i=0;i<4;i++) assert(result[i]==signal[i]);
    in.mBuffers[0].mNumberChannels=1;
    FCProcess(0,NULL,&in,NULL,&out,NULL,b);
    assert(FCGainStatus(b)==-1 && FCGainStatus(a)==1);
    for(int i=0;i<4;i++) assert(result[i]==0);
    FCGainFree(a);
    FCGainFree(b);
    puts("OK: independent stereo gains, ramp, mute, invalid stream");
}
