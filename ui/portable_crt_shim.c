#include <stdint.h>
#include <stddef.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

extern int __cdecl _crt_atexit(void (__cdecl *fn)(void));
int __cdecl atexit(void (__cdecl *fn)(void)) {
    return _crt_atexit(fn);
}

int __cdecl __signbit(double x) {
    union { double d; uint64_t u; } v;
    v.d = x;
    return (int)(v.u >> 63);
}

int __cdecl __signbitf(float x) {
    union { float f; uint32_t u; } v;
    v.f = x;
    return (int)(v.u >> 31);
}

double __cdecl __mingw_strtod(const char *s, char **endptr) {
    return strtod(s, endptr);
}

int __cdecl __mingw_fprintf(FILE *stream, const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    int r = __stdio_common_vfprintf(0, stream, format, NULL, ap);
    va_end(ap);
    return r;
}

int __cdecl __mingw_sprintf(char *buffer, const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    int r = __stdio_common_vsprintf(0, buffer, (size_t)-1, format, NULL, ap);
    va_end(ap);
    return r;
}

int __cdecl __mingw_snprintf(char *buffer, size_t count, const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    int r = __stdio_common_vsprintf(2 , buffer, count, format, NULL, ap);
    va_end(ap);
    return r;
}

int __cdecl __mingw_vsnprintf(char *buffer, size_t count, const char *format, va_list ap) {
    return __stdio_common_vsprintf(2, buffer, count, format, NULL, ap);
}

extern int32_t (__stdcall * const __imp_CoInitializeEx)(void *reserved, uint32_t coinit);
int32_t __stdcall CoInitializeEx(void *reserved, uint32_t coinit) {
    return __imp_CoInitializeEx(reserved, coinit);
}

__declspec(dllimport) void __stdcall RtlAcquireSRWLockExclusive(void *lock);
__declspec(dllimport) void __stdcall RtlReleaseSRWLockExclusive(void *lock);
__declspec(dllimport) void *__stdcall RtlAllocateHeap(void *heap, uint32_t flags, uintptr_t bytes);
__declspec(dllimport) void *__stdcall RtlReAllocateHeap(void *heap, uint32_t flags, void *mem, uintptr_t bytes);
__declspec(dllimport) uintptr_t __stdcall RtlSizeHeap(void *heap, uint32_t flags, const void *mem);
__declspec(dllimport) int32_t __stdcall RtlInitializeCriticalSection(void *cs);
__declspec(dllimport) int32_t __stdcall RtlDeleteCriticalSection(void *cs);
__declspec(dllimport) int32_t __stdcall RtlEnterCriticalSection(void *cs);
__declspec(dllimport) int32_t __stdcall RtlLeaveCriticalSection(void *cs);

void __stdcall AcquireSRWLockExclusive(void *lock) { RtlAcquireSRWLockExclusive(lock); }
void __stdcall ReleaseSRWLockExclusive(void *lock) { RtlReleaseSRWLockExclusive(lock); }
void *__stdcall HeapAlloc(void *heap, uint32_t flags, uintptr_t bytes) { return RtlAllocateHeap(heap, flags, bytes); }
void *__stdcall HeapReAlloc(void *heap, uint32_t flags, void *mem, uintptr_t bytes) { return RtlReAllocateHeap(heap, flags, mem, bytes); }
uintptr_t __stdcall HeapSize(void *heap, uint32_t flags, const void *mem) { return RtlSizeHeap(heap, flags, mem); }
void __stdcall InitializeCriticalSection(void *cs) { (void)RtlInitializeCriticalSection(cs); }
void __stdcall DeleteCriticalSection(void *cs) { (void)RtlDeleteCriticalSection(cs); }
void __stdcall EnterCriticalSection(void *cs) { (void)RtlEnterCriticalSection(cs); }
void __stdcall LeaveCriticalSection(void *cs) { (void)RtlLeaveCriticalSection(cs); }
