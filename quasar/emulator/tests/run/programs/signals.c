/* A Quasar program test (tests/run/run.sh): see darwin.h. */
#include "darwin.h"
typedef unsigned sigset_t;
struct sigaction { void (*handler)(int); sigset_t sa_mask; int sa_flags; };
void (*signal(int, void (*)(int)))(int);
int sigaction(int, const struct sigaction *, struct sigaction *);
int raise(int);
int kill(int, int);
int sigemptyset(sigset_t *);
int sigaddset(sigset_t *, int);
int sigismember(const sigset_t *, int);
int sigprocmask(int, const sigset_t *, sigset_t *);
int sigpending(sigset_t *);
int fork(void);
int waitpid(int, int *, int);
int pause(void);
static volatile int got[32];
static void h(int s) { got[s]++; }
int main(void) {
    signal(30, h);                          /* SIGUSR1 */
    raise(30);
    printf("SIGUSR1 handled: %d\n", got[30]);
    struct sigaction sa = { h, 0, 0 }, old;
    sigaction(31, &sa, 0);                  /* SIGUSR2 */
    kill(getpid(), 31);
    printf("SIGUSR2 by kill: %d\n", got[31]);
    sigaction(31, 0, &old);
    printf("old handler is ours: %d\n", old.handler == h);
    sigset_t set, pend;
    sigemptyset(&set);
    sigaddset(&set, 30);
    sigprocmask(1, &set, 0);                /* SIG_BLOCK */
    raise(30);
    sigpending(&pend);
    printf("blocked, pending: %d, handled: %d\n", sigismember(&pend, 30), got[30]);
    sigprocmask(2, &set, 0);                /* SIG_UNBLOCK */
    printf("unblocked, handled: %d\n", got[30]);
    sigaction(20, &sa, 0);                  /* SIGCHLD */
    int pid = fork();
    if (pid == 0) _exit(3);
    int st = 0;
    waitpid(pid, &st, 0);
    printf("child exit status %d, SIGCHLD %d\n", (st >> 8) & 0xff, got[20]);
    signal(31, 0);                          /* SIG_DFL again, for the child */
    pid = fork();
    if (pid == 0) { for (;;) pause(); }
    kill(pid, 31);
    waitpid(pid, &st, 0);
    printf("child killed by signal %d\n", st & 0x7f);
    sa.sa_flags = 0x40;                     /* SA_SIGINFO */
    printf("SA_SIGINFO: %d errno %d\n", sigaction(30, &sa, 0), errno);
    sa.sa_flags = 0;
    printf("SIGSEGV handler: %d errno %d\n", sigaction(11, &sa, 0), errno);
    printf("bad signal: %d errno %d\n", raise(40), errno);
    printf("SIG_IGN: %d\n", signal(30, (void (*)(int))1) == h);
    raise(30);
    printf("ignored: %d\n", got[30]);
    return 0;
}
