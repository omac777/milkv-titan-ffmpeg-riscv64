#include <va/va.h>
#include <va/va_drm.h>
#include <stdio.h>
#include <fcntl.h>
#include <unistd.h>
static struct { VAProfile p; const char *n; } q[] = {
 {VAProfileMPEG2Simple,"MPEG2Simple"},{VAProfileMPEG2Main,"MPEG2Main"},
 {VAProfileH264Main,"H264Main"},{VAProfileH264High,"H264High"},
 {VAProfileH264ConstrainedBaseline,"H264ConstrainedBaseline"},
 {VAProfileVC1Main,"VC1Main"},{VAProfileVC1Advanced,"VC1Advanced"},
 {VAProfileVP8Version0_3,"VP8_0_3"},{VAProfileHEVCMain,"HEVCMain"},
 {VAProfileVP9Profile0,"VP9Profile0"},{VAProfileVP9Profile2,"VP9Profile2"},
 {VAProfileAV1Profile0,"AV1Profile0"},
};
int main(void){
 int fd=open("/dev/dri/renderD128",O_RDWR); if(fd<0){perror("open");return 2;}
 VADisplay d=vaGetDisplayDRM(fd); int M=1,m=0;
 if(vaInitialize(d,&M,&m)){fprintf(stderr,"init fail\n");return 1;}
 for(unsigned i=0;i<sizeof q/sizeof *q;i++){
   VAEntrypoint ep[8]; int k=8;
   int rc=vaQueryConfigEntrypoints(d,q[i].p,ep,&k);
   if(rc!=VA_STATUS_SUCCESS){printf("  %-24s UNSUPPORTED (rc=%d)\n",q[i].n,rc);continue;}
   printf("  %-24s entries:",q[i].n);
   for(int j=0;j<k;j++) printf(" %d%s",ep[j],ep[j]==VAEntrypointVLD?"(VLD/DECODE)":"");
   printf("\n");
 }
 return 0;
}
