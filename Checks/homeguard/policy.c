// What the sandbox this runs under would let a process do, asked without doing it (Checks/homeguard.sh): nothing is read,
// opened, looked up or signalled, so it is as harmless with a rule missing as with all of them in place.
//   policy OPERATION               e.g. lsopen, appleevent-send
//   policy OPERATION path PATH     e.g. file-read-data, process-exec*
//   policy OPERATION name NAME     mach-lookup of a global name
//   policy signal PID              signal 0 to PID: it only asks whether one may be sent
// Prints `allowed` or `denied`, and nothing else (no path: it may be the person's home).
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <unistd.h>

extern int sandbox_check(pid_t pid, const char *operation, int type, ...);
enum { FILTER_NONE = 0, FILTER_PATH = 1, FILTER_GLOBAL_NAME = 2 };

int main(int argc, char **argv) {
    int said = -1;
    if (argc == 3 && strcmp(argv[1], "signal") == 0) {
        pid_t pid = (pid_t)atoi(argv[2]);
        if (pid > 1) said = kill(pid, 0) == 0 ? 0 : errno == EPERM ? 1 : -1;
    } else if (argc == 2) {
        said = sandbox_check(getpid(), argv[1], FILTER_NONE);
    } else if (argc == 4 && strcmp(argv[2], "path") == 0) {
        said = sandbox_check(getpid(), argv[1], FILTER_PATH, argv[3]);
    } else if (argc == 4 && strcmp(argv[2], "name") == 0) {
        said = sandbox_check(getpid(), argv[1], FILTER_GLOBAL_NAME, argv[3]);
    }
    if (said != 0 && said != 1) { printf("no answer\n"); return 2; }
    printf("%s\n", said ? "denied" : "allowed");
    return 0;
}
