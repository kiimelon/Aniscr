#include <zmq.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    void *ctx = zmq_ctx_new();

    if (!ctx) return 1;

    void *tx = zmq_socket(ctx, ZMQ_PAIR);
    void *rx = zmq_socket(ctx, ZMQ_PAIR);

    if (!tx || !rx) return 2;

    int timeout = 2000;
    int linger = 0;

    zmq_setsockopt(tx, ZMQ_SNDTIMEO,
                   &timeout, sizeof(timeout));
    zmq_setsockopt(rx, ZMQ_RCVTIMEO,
                   &timeout, sizeof(timeout));

    zmq_setsockopt(tx, ZMQ_LINGER,
                   &linger, sizeof(linger));
    zmq_setsockopt(rx, ZMQ_LINGER,
                   &linger, sizeof(linger));

    if (zmq_bind(rx, "inproc://aniscr-test"))
        return 3;

    if (zmq_connect(tx, "inproc://aniscr-test"))
        return 4;

    const char *message = "Aniscr ZeroMQ";

    int length = (int)strlen(message);

    if (zmq_send(tx, message, length, 0) != length)
        return 5;

    char result[128] = {0};

    int count = zmq_recv(rx, result,
                        sizeof(result)-1, 0);

    if (count != length ||
        memcmp(result, message, length))
        return 6;

    int major, minor, patch;

    zmq_version(&major, &minor, &patch);

    printf("ZeroMQ version: %d.%d.%d\n",
           major, minor, patch);

    printf("Received: %s\n", result);

    zmq_close(tx);
    zmq_close(rx);
    zmq_ctx_term(ctx);

    puts("In-process message round-trip: PASS");

    return 0;
}
