#pragma once
#include <stdint.h>

void plog_init(void);
void plog_append(void);
void plog_str(const char *s);
void plog_hex(const char *label, uint64_t v);

/* Snapshot of the record left by the previous boot (shim + XNU early log),
 * taken before plog_init wipes the zone; the shim shows it on screen. */
void plog_snapshot(void);
uint32_t plog_prev_len(void);
char plog_prev_at(uint32_t i);
