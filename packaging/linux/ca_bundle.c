/* Linked into the Linux release (scripts/build-linux-libs.sh), whose libcurl carries its own OpenSSL: before main,
   when neither SSL_CERT_FILE nor SSL_CERT_DIR is set, SSL_CERT_FILE names this distribution's CA bundle, the first
   of these that exists. docs/release.md, "Linux". */

#include <stdlib.h>
#include <unistd.h>

static const char *const teaide_ca_bundles[] = {
    "/etc/ssl/certs/ca-certificates.crt",
    "/etc/pki/tls/certs/ca-bundle.crt",
    "/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem",
    "/etc/ssl/ca-bundle.pem",
    "/etc/ssl/cert.pem",
};

__attribute__((constructor)) static void teaide_ca_bundle(void) {
  if (getenv("SSL_CERT_FILE") != NULL || getenv("SSL_CERT_DIR") != NULL) return;
  for (size_t i = 0; i < sizeof teaide_ca_bundles / sizeof teaide_ca_bundles[0]; i++)
    if (access(teaide_ca_bundles[i], R_OK) == 0) {
      setenv("SSL_CERT_FILE", teaide_ca_bundles[i], 0);
      return;
    }
}
