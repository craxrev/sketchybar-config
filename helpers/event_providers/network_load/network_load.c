#include <unistd.h>
#include "network.h"
#include "../sketchybar.h"

int main (int argc, char** argv) {
  float update_freq;
  if (argc < 4 || (sscanf(argv[3], "%f", &update_freq) != 1)) {
    printf("Usage: %s \"<interface>\" \"<event-name>\" \"<event_freq>\"\n", argv[0]);
    exit(1);
  }

  alarm(0);
  // Setup the event in sketchybar
  char event_message[512];
  snprintf(event_message, 512, "--add event '%s'", argv[2]);
  sketchybar(event_message);

  struct network network;
  network_init(&network, argv[1]);
  char trigger_message[512];
  for (;;) {
    // Acquire new info
    network_update(&network);

    // Prepare the event message with consistent 7-character width using zero padding
    char upload_str[16];
    char download_str[16];

    // Format upload with zero padding for consistent width
    if (network.up < 10.0) {
      // Format as "X.X" + unit (4 chars) = 7 chars total
      snprintf(upload_str, sizeof(upload_str), "%.1f%s", network.up, unit_str[network.up_unit]);
    } else if (network.up < 100.0) {
      // Format as "0XX" + unit (4 chars) = 7 chars total
      snprintf(upload_str, sizeof(upload_str), "%03.0f%s", network.up, unit_str[network.up_unit]);
    } else {
      // Format as "XXX" + unit (4 chars) = 7 chars total
      snprintf(upload_str, sizeof(upload_str), "%.0f%s", network.up, unit_str[network.up_unit]);
    }

    // Format download with zero padding for consistent width
    if (network.down < 10.0) {
      // Format as "X.X" + unit (4 chars) = 7 chars total
      snprintf(download_str, sizeof(download_str), "%.1f%s", network.down, unit_str[network.down_unit]);
    } else if (network.down < 100.0) {
      // Format as "0XX" + unit (4 chars) = 7 chars total
      snprintf(download_str, sizeof(download_str), "%03.0f%s", network.down, unit_str[network.down_unit]);
    } else {
      // Format as "XXX" + unit (4 chars) = 7 chars total
      snprintf(download_str, sizeof(download_str), "%.0f%s", network.down, unit_str[network.down_unit]);
    }

    snprintf(trigger_message,
             512,
             "--trigger '%s' upload='%s' download='%s'",
             argv[2],
             upload_str,
             download_str);

    // Trigger the event
    sketchybar(trigger_message);

    // Wait
    usleep(update_freq * 1000000);
  }
  return 0;
}
