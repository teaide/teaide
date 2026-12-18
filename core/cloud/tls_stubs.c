/* TLS through the system's libcurl, connect only: the certificate is always checked against the roots and the host. */

#define CAML_NAME_SPACE
#include <caml/alloc.h>
#include <caml/bigarray.h>
#include <caml/custom.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/threads.h>
#include <curl/curl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
  CURL *curl;
} line;

#define Line_val(v) ((line *)Data_custom_val(v))

static void line_finalize(value handle) {
  line *l = Line_val(handle);
  if (l->curl != NULL) {
    curl_easy_cleanup(l->curl);
    l->curl = NULL;
  }
}

static struct custom_operations line_operations = {
    "teaide.cloud.tls.line",   line_finalize,         custom_compare_default,     custom_hash_default,
    custom_serialize_default, custom_deserialize_default, custom_compare_ext_default, custom_fixed_length_default};

static value refusal(int tag, const char *report) {
  CAMLparam0();
  CAMLlocal3(text, reason, result);
  text = caml_copy_string(report);
  reason = caml_alloc(1, tag);
  Store_field(reason, 0, text);
  result = caml_alloc(1, 1);
  Store_field(result, 0, reason);
  CAMLreturn(result);
}

value teaide_tls_open(value host, value port, value anchor) {
  CAMLparam3(host, port, anchor);
  CAMLlocal2(handle, result);
  static int initialised = 0;
  char url[300];
  char error[CURL_ERROR_SIZE];
  char *anchor_file = NULL;
  CURL *curl;
  CURLcode code;
  if (caml_string_length(host) > 253) CAMLreturn(refusal(0, "the host name is too long"));
  if (!initialised) {
    if (curl_global_init(CURL_GLOBAL_DEFAULT) != CURLE_OK) CAMLreturn(refusal(0, "libcurl did not start"));
    initialised = 1;
  }
  snprintf(url, sizeof url, "https://%s:%d/", String_val(host), Int_val(port));
  if (Is_some(anchor)) anchor_file = strdup(String_val(Some_val(anchor)));
  curl = curl_easy_init();
  if (curl == NULL) {
    free(anchor_file);
    CAMLreturn(refusal(0, "libcurl could not make a handle"));
  }
  error[0] = '\0';
  curl_easy_setopt(curl, CURLOPT_URL, url);
  curl_easy_setopt(curl, CURLOPT_CONNECT_ONLY, 1L);
  curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
  curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT_MS, 10000L);
  curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, 1L);
  curl_easy_setopt(curl, CURLOPT_SSL_VERIFYHOST, 2L);
  curl_easy_setopt(curl, CURLOPT_SSLVERSION, (long)CURL_SSLVERSION_TLSv1_2);
  curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, error);
  curl_easy_setopt(curl, CURLOPT_PROXY, "");
  curl_easy_setopt(curl, CURLOPT_HTTP_VERSION, (long)CURL_HTTP_VERSION_1_1);
  curl_easy_setopt(curl, CURLOPT_SSL_ENABLE_ALPN, 0L);
  if (anchor_file != NULL) {
    curl_easy_setopt(curl, CURLOPT_CAINFO, anchor_file);
    curl_easy_setopt(curl, CURLOPT_CAPATH, NULL);
  }
  caml_release_runtime_system();
  code = curl_easy_perform(curl);
  caml_acquire_runtime_system();
  free(anchor_file);
  curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, NULL);
  if (code != CURLE_OK) {
    char report[CURL_ERROR_SIZE + 64];
    snprintf(report, sizeof report, "%s", error[0] != '\0' ? error : curl_easy_strerror(code));
    curl_easy_cleanup(curl);
    switch (code) {
    case CURLE_PEER_FAILED_VERIFICATION:
    case CURLE_SSL_CACERT_BADFILE:
    case CURLE_SSL_ISSUER_ERROR:
    case CURLE_SSL_PINNEDPUBKEYNOTMATCH:
      CAMLreturn(refusal(1, report));
    default:
      CAMLreturn(refusal(0, report));
    }
  }
  handle = caml_alloc_custom(&line_operations, sizeof(line), 0, 1);
  Line_val(handle)->curl = curl;
  result = caml_alloc(1, 0);
  Store_field(result, 0, handle);
  CAMLreturn(result);
}

value teaide_tls_socket(value handle) {
  CAMLparam1(handle);
  curl_socket_t socket = CURL_SOCKET_BAD;
  if (Line_val(handle)->curl == NULL || curl_easy_getinfo(Line_val(handle)->curl, CURLINFO_ACTIVESOCKET, &socket) != CURLE_OK ||
      socket == CURL_SOCKET_BAD)
    caml_failwith("the TLS connection has no socket");
  CAMLreturn(Val_int(socket));
}

static value moved(CURLcode code, size_t count) {
  CAMLparam0();
  CAMLlocal2(result, text);
  if (code == CURLE_AGAIN) CAMLreturn(Val_int(0));
  if (code != CURLE_OK) {
    text = caml_copy_string(curl_easy_strerror(code));
    result = caml_alloc(1, 1);
    Store_field(result, 0, text);
    CAMLreturn(result);
  }
  result = caml_alloc(1, 0);
  Store_field(result, 0, Val_long(count));
  CAMLreturn(result);
}

value teaide_tls_receive(value handle, value buffer, value offset, value length) {
  CAMLparam4(handle, buffer, offset, length);
  size_t count = 0;
  if (Line_val(handle)->curl == NULL) CAMLreturn(moved(CURLE_RECV_ERROR, 0));
  CAMLreturn(moved(curl_easy_recv(Line_val(handle)->curl, (char *)Caml_ba_data_val(buffer) + Long_val(offset), Long_val(length), &count), count));
}

value teaide_tls_send(value handle, value buffer, value offset, value length) {
  CAMLparam4(handle, buffer, offset, length);
  size_t count = 0;
  if (Line_val(handle)->curl == NULL) CAMLreturn(moved(CURLE_SEND_ERROR, 0));
  CAMLreturn(moved(curl_easy_send(Line_val(handle)->curl, (char *)Caml_ba_data_val(buffer) + Long_val(offset), Long_val(length), &count), count));
}

value teaide_tls_close(value handle) {
  CAMLparam1(handle);
  line_finalize(handle);
  CAMLreturn(Val_unit);
}
