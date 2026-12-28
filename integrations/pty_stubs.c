#define _DARWIN_C_SOURCE
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#ifdef __APPLE__
#include <libproc.h>
#else
#include <sys/syscall.h>
#endif

#include <caml/alloc.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/unixsupport.h>

#define MOST_PIDS 32768
#define MOST_SESSIONS 4096

static char **copied(value array)
{
  mlsize_t count = Wosize_val(array);
  char **out = malloc((count + 1) * sizeof(char *));
  if (out == NULL) caml_raise_out_of_memory();
  for (mlsize_t i = 0; i < count; i++) out[i] = strdup(String_val(Field(array, i)));
  out[count] = NULL;
  return out;
}

static void released(char **strings)
{
  for (char **at = strings; *at != NULL; at++) free(*at);
  free(strings);
}

static long open_limit(void)
{
  long limit = sysconf(_SC_OPEN_MAX);
  return limit < 0 || limit > 65536 ? 65536 : limit;
}

static void closed_from(int first, long limit, int kept)
{
  for (long fd = first; fd < limit; fd++)
    if (fd != kept) close((int)fd);
}

static void plain_signals(void)
{
  struct sigaction plain;
  memset(&plain, 0, sizeof plain);
  plain.sa_handler = SIG_DFL;
  for (int signal = 1; signal < NSIG; signal++) sigaction(signal, &plain, NULL);
  sigset_t none;
  sigemptyset(&none);
  sigprocmask(SIG_SETMASK, &none, NULL);
}

static int members(pid_t session, pid_t *out, int most)
{
  int found = 0;
  pid_t self = getpid();
#ifdef __APPLE__
  static pid_t listed[MOST_PIDS];
  int count = proc_listallpids(listed, sizeof listed);
  for (int i = 0; i < count && found < most; i++)
    if (listed[i] > 0 && listed[i] != self && getsid(listed[i]) == session) out[found++] = listed[i];
#else
  struct entry {
    uint64_t inode;
    int64_t offset;
    unsigned short length;
    unsigned char type;
    char name[];
  };
  _Alignas(struct entry) char entries[32768];
  int processes = open("/proc", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  if (processes < 0) return 0;
  long got;
  while (found < most && (got = syscall(SYS_getdents64, processes, entries, sizeof entries)) > 0)
    for (long at = 0; at < got && found < most; at += ((struct entry *)(entries + at))->length) {
      long pid = 0;
      const char *digit = ((struct entry *)(entries + at))->name;
      for (; *digit >= '0' && *digit <= '9' && pid <= 4194304; digit++) pid = pid * 10 + (*digit - '0');
      if (*digit == '\0' && pid > 0 && pid != self && getsid((pid_t)pid) == session) out[found++] = (pid_t)pid;
    }
  close(processes);
#endif
  return found;
}

static void swept(const pid_t *sessions, int count, int signal)
{
  static pid_t victims[MOST_PIDS];
  for (int s = 0; s < count; s++) {
    int found = members(sessions[s], victims, MOST_PIDS);
    for (int i = 0; i < found; i++) kill(victims[i], signal);
  }
}

static value spawned(int pid, int output)
{
  CAMLparam0();
  CAMLlocal1(result);
  result = caml_alloc_tuple(2);
  Store_field(result, 0, Val_int(pid));
  Store_field(result, 1, Val_int(output));
  CAMLreturn(result);
}

static value piped(value program, value argv, value env, value cwd)
{
  CAMLparam4(program, argv, env, cwd);
  int ends[2];
  if (pipe(ends) < 0) uerror("pipe", Nothing);
  fcntl(ends[0], F_SETFD, FD_CLOEXEC);
  fcntl(ends[1], F_SETFD, FD_CLOEXEC);
  char *path = strdup(String_val(program));
  char *dir = strdup(String_val(cwd));
  char **arguments = copied(argv);
  char **environment = copied(env);
  long limit = open_limit();
  pid_t pid = fork();
  if (pid == 0) {
    plain_signals();
    setsid();
    int null = open("/dev/null", O_RDONLY);
    if (null < 0) _exit(126);
    dup2(null, 0);
    dup2(ends[1], 1);
    dup2(ends[1], 2);
    closed_from(3, limit, -1);
    if (chdir(dir) < 0) _exit(126);
    execve(path, arguments, environment);
    _exit(127);
  }
  int error = errno;
  free(path);
  free(dir);
  released(arguments);
  released(environment);
  close(ends[1]);
  if (pid < 0) {
    close(ends[0]);
    unix_error(error, "fork", Nothing);
  }
  CAMLreturn(spawned(pid, ends[0]));
}

CAMLprim value teaide_pty_spawn_native(value program, value argv, value env, value cwd, value size, value device)
{
  CAMLparam5(program, argv, env, cwd, size);
  CAMLxparam1(device);
  if (Int_val(device) != 0) CAMLreturn(piped(program, argv, env, cwd));
  struct winsize window;
  memset(&window, 0, sizeof window);
  window.ws_col = (unsigned short)Int_val(Field(size, 0));
  window.ws_row = (unsigned short)Int_val(Field(size, 1));

  int master = posix_openpt(O_RDWR | O_NOCTTY);
  if (master < 0) uerror("posix_openpt", Nothing);
  fcntl(master, F_SETFD, FD_CLOEXEC);
  if (grantpt(master) < 0 || unlockpt(master) < 0) {
    int error = errno;
    close(master);
    unix_error(error, "grantpt", Nothing);
  }
  char slave[256];
  const char *name = ptsname(master);
  if (name == NULL || strlen(name) >= sizeof slave) {
    int error = name == NULL ? errno : ENAMETOOLONG;
    close(master);
    unix_error(error, "ptsname", Nothing);
  }
  strcpy(slave, name);
  ioctl(master, TIOCSWINSZ, &window);

  char *path = strdup(String_val(program));
  char *dir = strdup(String_val(cwd));
  char **arguments = copied(argv);
  char **environment = copied(env);
  long limit = open_limit();

  pid_t pid = fork();
  if (pid == 0) {
    plain_signals();
    setsid();
    int terminal = open(slave, O_RDWR);
    if (terminal < 0) _exit(126);
    ioctl(terminal, TIOCSCTTY, 0);
    ioctl(terminal, TIOCSWINSZ, &window);
    dup2(terminal, 0);
    dup2(terminal, 1);
    dup2(terminal, 2);
    closed_from(3, limit, -1);
    if (chdir(dir) < 0) _exit(126);
    execve(path, arguments, environment);
    _exit(127);
  }
  int error = errno;
  free(path);
  free(dir);
  released(arguments);
  released(environment);
  if (pid < 0) {
    close(master);
    unix_error(error, "fork", Nothing);
  }
  CAMLreturn(spawned(pid, master));
}

CAMLprim value teaide_pty_spawn_bytecode(value *argv, int argn)
{
  (void)argn;
  return teaide_pty_spawn_native(argv[0], argv[1], argv[2], argv[3], argv[4], argv[5]);
}

CAMLprim value teaide_pty_resize(value master, value size)
{
  struct winsize window;
  memset(&window, 0, sizeof window);
  window.ws_col = (unsigned short)Int_val(Field(size, 0));
  window.ws_row = (unsigned short)Int_val(Field(size, 1));
  if (ioctl(Int_val(master), TIOCSWINSZ, &window) < 0) uerror("ioctl", Nothing);
  return Val_unit;
}

CAMLprim value teaide_session_members(value session)
{
  CAMLparam1(session);
  CAMLlocal1(result);
  static pid_t found[MOST_PIDS];
  int count = members((pid_t)Int_val(session), found, MOST_PIDS);
  if (count == 0) CAMLreturn(Atom(0));
  result = caml_alloc_tuple(count);
  for (int i = 0; i < count; i++) Store_field(result, i, Val_int(found[i]));
  CAMLreturn(result);
}

CAMLprim value teaide_session_guard(value lifeline)
{
  int watched = Int_val(lifeline);
  long limit = open_limit();
  pid_t pid = fork();
  if (pid == 0) {
    static pid_t sessions[MOST_SESSIONS];
    int count = 0;
    plain_signals();
    setsid();
    struct sigaction ignored;
    memset(&ignored, 0, sizeof ignored);
    ignored.sa_handler = SIG_IGN;
    int quiet[] = { SIGHUP, SIGINT, SIGQUIT, SIGTERM, SIGPIPE, SIGTSTP, SIGTTIN, SIGTTOU };
    for (size_t i = 0; i < sizeof quiet / sizeof quiet[0]; i++) sigaction(quiet[i], &ignored, NULL);
    closed_from(0, limit, watched);
    unsigned char message[5];
    size_t have = 0;
    for (;;) {
      ssize_t got = read(watched, message + have, sizeof message - have);
      if (got < 0 && errno == EINTR) continue;
      if (got <= 0) break;
      have += (size_t)got;
      if (have < sizeof message) continue;
      have = 0;
      pid_t session = (pid_t)(((uint32_t)message[1] << 24) | ((uint32_t)message[2] << 16) | ((uint32_t)message[3] << 8) | message[4]);
      if (message[0] == '+' && count < MOST_SESSIONS) sessions[count++] = session;
      if (message[0] == '-')
        for (int i = 0; i < count; i++)
          if (sessions[i] == session) {
            sessions[i] = sessions[--count];
            break;
          }
    }
    swept(sessions, count, SIGHUP);
    swept(sessions, count, SIGTERM);
    struct timespec pause = { 3, 0 };
    while (nanosleep(&pause, &pause) < 0 && errno == EINTR) {}
    swept(sessions, count, SIGKILL);
    _exit(0);
  }
  if (pid < 0) uerror("fork", Nothing);
  return Val_int(pid);
}
