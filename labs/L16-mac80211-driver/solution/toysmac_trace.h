/* SPDX-License-Identifier: GPL-2.0 */
/* One tracepoint: every frame that toysmac puts on its simulated medium. */
#undef TRACE_SYSTEM
#define TRACE_SYSTEM toysmac

#if !defined(TOYSMAC_TRACE_H) || defined(TRACE_HEADER_MULTI_READ)
#define TOYSMAC_TRACE_H

#include <linux/tracepoint.h>

TRACE_EVENT(toysmac_air,
	TP_PROTO(int radio, u16 fc, u16 freq, unsigned int len, bool acked),
	TP_ARGS(radio, fc, freq, len, acked),
	TP_STRUCT__entry(
		__field(int, radio)
		__field(u16, fc)
		__field(u16, freq)
		__field(unsigned int, len)
		__field(bool, acked)
	),
	TP_fast_assign(
		__entry->radio = radio;
		__entry->fc = fc;
		__entry->freq = freq;
		__entry->len = len;
		__entry->acked = acked;
	),
	TP_printk("radio=%d fc=0x%04x freq=%u len=%u acked=%d",
		  __entry->radio, __entry->fc, __entry->freq, __entry->len,
		  __entry->acked)
);

#endif /* TOYSMAC_TRACE_H */

#undef TRACE_INCLUDE_PATH
#define TRACE_INCLUDE_PATH .
#undef TRACE_INCLUDE_FILE
#define TRACE_INCLUDE_FILE toysmac_trace
#include <trace/define_trace.h>
