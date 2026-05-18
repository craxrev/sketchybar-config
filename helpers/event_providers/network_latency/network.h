#pragma once

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/time.h>

#define PING_COUNT 1
#define TIMEOUT_MS 1000

// Function to measure ping to a host using ICMP
static inline double measure_ping(const char* host) {
    char command[256];
    double total_time = 0.0;
    int successful_pings = 0;
    
    // Use ping command with count and timeout (macOS compatible)
    snprintf(command, sizeof(command), "ping -c %d -t %d %s 2>/dev/null | grep 'time=' | awk -F'time=' '{print $2}' | awk '{print $1}'", 
             PING_COUNT, TIMEOUT_MS / 1000, host);
    
    FILE *fp = popen(command, "r");
    if (fp == NULL) {
        return -1.0;
    }
    
    char line[256];
    while (fgets(line, sizeof(line), fp) != NULL) {
        double ping_time;
        if (sscanf(line, "%lf", &ping_time) == 1) {
            total_time += ping_time;
            successful_pings++;
        }
    }
    
    pclose(fp);
    
    if (successful_pings == 0) {
        // Try alternative ping format for macOS
        snprintf(command, sizeof(command), "ping -c %d %s 2>/dev/null | grep 'time=' | awk -F'time=' '{print $2}' | awk '{print $1}'", 
                 PING_COUNT, host);
        
        FILE *fp2 = popen(command, "r");
        if (fp2 == NULL) {
            return -1.0;
        }
        
        total_time = 0.0;
        successful_pings = 0;
        while (fgets(line, sizeof(line), fp2) != NULL) {
            double ping_time;
            if (sscanf(line, "%lf", &ping_time) == 1) {
                total_time += ping_time;
                successful_pings++;
            }
        }
        
        pclose(fp2);
        
        if (successful_pings == 0) {
            return -1.0;
        }
    }
    
    return total_time / successful_pings;
}