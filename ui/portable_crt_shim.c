/*
 * Minimal UCRT / x86_64 Windows CRT shim for the single-file Approach B portable build
 * (FPC 3.2.4 program linking Zig + Direct2D/DirectComposition + Lua 5.5.1 + SQLite 3.55.0).
 *
 * Keeps the portable binary 100% self-contained against built-in Windows OS DLLs only
 * (ucrtbase.dll, ntdll.dll, kernel32.dll) with zero external runtime libraries and
 * zero auto-import pseudo-relocations (--disable-auto-import).
 */

#include <stdint.h>
#include <stddef.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

/* 1. UCRT atexit bridge */
extern int __cdecl _crt_atexit(void (__cdecl *fn)(void));
int __cdecl atexit(void (__cdecl *fn)(void)) {
    return _crt_atexit(fn);
}

/* 2. IEEE-754 signbit helpers (used by SQLite 3.55.0) */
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

/* 3. Forward MinGW stdio/strtod symbols directly to Windows 10/11 built-in UCRT
 *    (__stdio_common_vfprintf / __stdio_common_vsprintf are already declared in <stdio.h>). */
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
    int r = __stdio_common_vsprintf(2 /* _CRT_INTERNAL_PRINTF_STANDARD_SNPRINTF_BEHAVIOR */, buffer, count, format, NULL, ap);
    va_end(ap);
    return r;
}

int __cdecl __mingw_vsnprintf(char *buffer, size_t count, const char *format, va_list ap) {
    return __stdio_common_vsprintf(2, buffer, count, format, NULL, ap);
}

/* 4. Real .text wrappers for forwarded Windows OS exports (kernel32->ntdll, ole32->combase)
 *    so GNU ld (--disable-auto-import) never emits __fu* data pseudo-relocations. */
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

