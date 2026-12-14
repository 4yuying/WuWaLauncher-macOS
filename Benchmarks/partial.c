#include <unistd.h>
#include <mach/mach_time.h>
#include <libproc.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <sys/resource.h>
#include <stdio.h>
#include <stdint.h>
#include <time.h>
#include <stdlib.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <errno.h>
typedef struct {atomic_bool done;atomic_ullong count[4];} Shared;
static volatile uint64_t result;
static double now(void) {return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)/1.e9;}
static uint64_t work(uint64_t seed,int n){
 for(int i=0;i<n;i++){ seed^=seed<<13; seed^=seed>>7; seed^=seed<<17; }
 return seed;
}
static int cmp(const void *A,const void *B) {
 double a=*(const double*)A,b=*(const double*)B;
 return a<b?-1:a>b;
}
static int pri(pid_t pid){
 struct proc_taskallinfo x;
 if(proc_pidinfo(pid,PROC_PIDTASKALLINFO,0,&x,sizeof x)!=sizeof x||x.pbsd.pbi_ppid!=(uint32_t)getpid())return -1;
 return x.ptinfo.pti_priority;
}
int main(int argc,char**argv) {
 int N=argc>=2?atoi(argv[1]):2;
 int K=argc>=3?atoi(argv[2]):N;
 if(K<1||K>N) return 9;
 if(N<1||N>4)return 1;
 Shared* s=mmap(NULL,sizeof(Shared),PROT_READ|PROT_WRITE,MAP_ANON|MAP_SHARED,-1,0);
 if(s==MAP_FAILED)return 1;
 pid_t p[4];
 double deadline=now()+18.;
 uint64_t z=0x123456789ABC;
 for(int j=0;j<N;j++){
  pid_t c=fork();
  if(c<0){s->done=1;return 2;}
  if(!c){
   unsigned long long i=0;
   while(!s->done&&now()<deadline&&getppid()!=1){
     z=work(z,400000);
     s->count[j]=++i;
   }
   result=z;
   _exit(0);
  }
  p[j]=c;
 }
 usleep(120000);
 int status=0;
 int order[]={0,1,1,0,1,0,0,1};
 printf("workers,round,background,observed_scheduler_priority,foreground_work_ms_p50,foreground_work_ms_p95,background_blocks_per_s\n");
 for(int i=0;i<8;i++){
  if(now()>deadline-1.8){status=3;break;}
  for(int j=0;j<N;j++){
   if(pri(p[j])<0||setpriority(PRIO_DARWIN_PROCESS,p[j],order[i]&&j<K?PRIO_DARWIN_BG:0))status=4;
  }
  usleep(200000);
  int actual=pri(p[0]);
  for(int j=0;j<N;j++)if(pri(p[j])!=(order[i]&&j<K?4:31))status=5;
  if(status)break;
  double measure[400];
  unsigned long long start=0,end=0;
  for(int j=0;j<N;j++) start+=s->count[j];
  double t=now();
  int k=0;
  while(now()<t+1.05&&k<400){
   double a=now();
   z=work(z,4500000); result=z;
   measure[k++]=1000*(now()-a);
   usleep(2200);
  }
  double dt=now()-t;
  for(int j=0;j<N;j++)end+=s->count[j];
  qsort(measure,k,sizeof(double),cmp);
  if(k<20){status=6;break;}
  printf("%d,%d,%d,%d,%.4f,%.4f,%.2f\n",N,i+1,order[i],actual,measure[k/2],measure[(k*95)/100],(end-start)/dt);fflush(stdout);
 }
 for(int j=0;j<N;j++) if(pri(p[j])>=0) setpriority(PRIO_DARWIN_PROCESS,p[j],0);
 usleep(120000);
 for(int j=0;j<N;j++) if(pri(p[j])!=31)status=7;
 s->done=true;
 for(int j=0;j<N;j++)waitpid(p[j],NULL,0);
 fprintf(stderr,"Children reaped: %d. Status %d.\n",N,status);
 return status;
}
