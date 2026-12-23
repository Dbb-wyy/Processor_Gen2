#pragma once
#include <stdint.h>
#define portSTACK_TYPE uint32_t
#define portBASE_TYPE long
typedef portSTACK_TYPE StackType_t;
typedef long BaseType_t;
typedef unsigned long UBaseType_t;
typedef uint32_t TickType_t;
#define portMAX_DELAY UINT32_MAX
#define portSTACK_GROWTH (-1)
#define portBYTE_ALIGNMENT 16
#define portTICK_PERIOD_MS (1000u/configTICK_RATE_HZ)
#define portTICK_TYPE_IS_ATOMIC 1
#define portYIELD() __asm__ volatile("ecall" ::: "memory")
#define portDISABLE_INTERRUPTS() __asm__ volatile("csrci mstatus,8" ::: "memory")
#define portENABLE_INTERRUPTS() __asm__ volatile("csrsi mstatus,8" ::: "memory")
void vPortEnterCritical(void);
void vPortExitCritical(void);
#define portENTER_CRITICAL() vPortEnterCritical()
#define portEXIT_CRITICAL() vPortExitCritical()
#define portNOP() __asm__ volatile("nop")
#define portTASK_FUNCTION_PROTO(fn,arg) void fn(void *arg)
#define portTASK_FUNCTION(fn,arg) void fn(void *arg)
