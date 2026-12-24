#define _GNU_SOURCE
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <fcntl.h>
extern char **environ;
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e3+t.tv_nsec/1e6;}
static int cmp(const void*a,const void*b){double x=*(double*)a,y=*(double*)b;return (x>y)-(x<y);}
/* bench ROUNDS "cmd args" "cmd args" ... : alternates the commands each round */
int main(int c,char**v){int n=atoi(v[1]),k=c-2;double*w=calloc(n*k*4,sizeof*w);
#define W(m,i,r) w[((m)*k+(i))*n+(r)]
char**av[32];for(int i=0;i<k;i++){char*s=strdup(v[i+2]);av[i]=calloc(32,sizeof(char*));int j=0;for(char*p=strtok(s," ");p;p=strtok(0," "))av[i][j++]=p;}
for(int r=-3;r<n;r++)for(int q=0;q<k;q++){int i=(q+(r+3))%k;pid_t p;struct rusage u;int st;posix_spawn_file_actions_t f;posix_spawn_file_actions_init(&f);posix_spawn_file_actions_addopen(&f,1,"/dev/null",O_WRONLY,0);posix_spawn_file_actions_addopen(&f,2,"/dev/null",O_WRONLY,0);
double t=now();if(posix_spawnp(&p,av[i][0],&f,0,av[i],environ)){perror(av[i][0]);return 1;}wait4(p,&st,0,&u);t=now()-t;if(r<0)continue;
W(0,i,r)=t;W(1,i,r)=u.ru_utime.tv_sec*1e3+u.ru_utime.tv_usec/1e3;W(2,i,r)=u.ru_stime.tv_sec*1e3+u.ru_stime.tv_usec/1e3;W(3,i,r)=u.ru_minflt;}
printf("%8s %8s %8s %8s %8s %8s %8s  cmd (n=%d)\n","min","p25","median","p90","user","sys","minflt",n);
for(int i=0;i<k;i++){for(int m=0;m<4;m++)qsort(&W(m,i,0),n,sizeof(double),cmp);printf("%8.2f %8.2f %8.2f %8.2f %8.2f %8.2f %8.0f  %s\n",W(0,i,0),W(0,i,n/4),W(0,i,n/2),W(0,i,n*9/10),W(1,i,n/2),W(2,i,n/2),W(3,i,n/2),v[i+2]);}
FILE*f=fopen("/proc/loadavg","r");char b[99]={0};fgets(b,99,f);printf("load %s",b);}
