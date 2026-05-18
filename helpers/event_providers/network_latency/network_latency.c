#include "network.h"
#include "../sketchybar.h"

int main(int argc, char** argv) {
    if (argc < 3) {
        printf("Usage: %s \"<router-ip>\" \"<event-name>\"\n", argv[0]);
        printf("Example: %s \"192.168.1.1\" \"network_update\"\n", argv[0]);
        exit(1);
    }

    const char* router_ip = argv[1];
    const char* event_name = argv[2];

    alarm(0);

    // Setup the event in sketchybar
    char event_message[512];
    snprintf(event_message, 512, "--add event '%s'", event_name);
    sketchybar(event_message);

    char trigger_message[512];
    for (;;) {
        struct timeval start_time;
        gettimeofday(&start_time, NULL);

        // Measure ping to router
        double local_latency = measure_ping(router_ip);

        if (local_latency >= 0) {
            // Format latency as integer
            char local_latency_str[16];
            snprintf(local_latency_str, sizeof(local_latency_str), "%.0f", local_latency);

            snprintf(trigger_message,
                     512,
                     "--trigger '%s' local_latency='%s'",
                     event_name,
                     local_latency_str);

            // Trigger the event
            sketchybar(trigger_message);
        } else {
            // If ping failed, send error value
            snprintf(trigger_message,
                     512,
                     "--trigger '%s' local_latency='%d'",
                     event_name,
                     -1);

            // Trigger the event
            sketchybar(trigger_message);
        }

        // Calculate actual sleep time accounting for ping measurement duration
        struct timeval end_time;
        gettimeofday(&end_time, NULL);

        long elapsed_us = (end_time.tv_sec - start_time.tv_sec) * 1000000L +
                         (end_time.tv_usec - start_time.tv_usec);
        long remaining_us = 1000000L - elapsed_us;

        if (remaining_us > 0) {
            usleep(remaining_us);
        }
    }

    return 0;
}
