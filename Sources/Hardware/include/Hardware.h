#pragma once

// Returns the hottest available CPU sensor on Apple M2, or NAN.
double flox_cpu_temperature(void);

#include <stdint.h>

// Retained handle for a session-bound virtual display. Pass it to destroy.
void *flox_virtual_display_create(uint32_t serial, uint32_t *display_id);
void flox_virtual_display_destroy(void *handle);

// A volatile override for an exact display connection. NULL restores its factory EDID.
int flox_set_virtual_edid(uint32_t display_id, const uint8_t *bytes, uint32_t length);

// Returns -1 when the display does not report automatic brightness.
int flox_display_auto_brightness(uint32_t display_id);
int flox_set_display_auto_brightness(uint32_t display_id, int enabled);
