/* Linked into the Linux release (scripts/build-linux-libs.sh): every __wrap_X here replaces glibc's X through
   ld --wrap=X, bound to the version x86_64's and aarch64's first glibc had, so a build on a newer glibc still
   starts on glibc 2.35 (Ubuntu 22.04). docs/release.md, "Linux". */

#if defined(__x86_64__)
#define TEAIDE_GLIBC_BASE "GLIBC_2.2.5"
#elif defined(__aarch64__)
#define TEAIDE_GLIBC_BASE "GLIBC_2.17"
#else
#error "a Linux release is built for x86_64 or aarch64 only"
#endif

__asm__(".symver teaide_fmod, fmod@" TEAIDE_GLIBC_BASE);
__asm__(".symver teaide_strtol, strtol@" TEAIDE_GLIBC_BASE);
__asm__(".symver teaide_strtoul, strtoul@" TEAIDE_GLIBC_BASE);
__asm__(".symver teaide_strtoll, strtoll@" TEAIDE_GLIBC_BASE);
__asm__(".symver teaide_strtoull, strtoull@" TEAIDE_GLIBC_BASE);

double teaide_fmod(double, double);
long teaide_strtol(const char *, char **, int);
unsigned long teaide_strtoul(const char *, char **, int);
long long teaide_strtoll(const char *, char **, int);
unsigned long long teaide_strtoull(const char *, char **, int);

double __wrap_fmod(double x, double y) { return teaide_fmod(x, y); }

long __wrap___isoc23_strtol(const char *text, char **end, int base) { return teaide_strtol(text, end, base); }

unsigned long __wrap___isoc23_strtoul(const char *text, char **end, int base) { return teaide_strtoul(text, end, base); }

long long __wrap___isoc23_strtoll(const char *text, char **end, int base) { return teaide_strtoll(text, end, base); }

unsigned long long __wrap___isoc23_strtoull(const char *text, char **end, int base) {
  return teaide_strtoull(text, end, base);
}
