// Check-only: makes a check program unable to play the alert sound or flash the screen. Linked (as a needed library) into
// every check binary by Checks/silence/build.sh, never into the app.
//
// Why: a check program that synthesizes key events can make AppKit beep (a keyDown nobody handles ends at
// -[NSResponder noResponderFor:], a text view refusing a command, ...). Every beep is NSBeep(), and on this macOS NSBeep
// does two things through AppKit's import table, by the user's alert settings:
//   - AudioServicesPlayAlertSound(kSystemSoundID_UserPreferredAlert = 0x1000)   (AudioToolbox: the alert sound)
//   - SLDisplayDefaultVisualBell()                       (SkyLight: "Flash the screen when an alert sound occurs")
// Both are calls across libraries, so dyld interposing reaches them: the __interpose tuples below make dyld point every
// loaded image's import of these functions (AppKit's own, in the shared cache, included) at a stub here that only counts.
// The other ways to play a system sound (the system-sound and with-completion variants) and NSSound's -play are stubbed
// the same way, and -noResponderFor: (the usual beeper for an unhandled key) counts instead of beeping.
//
// Guard: before main(), the constructor checks, without calling anything, that dlsym answers with the stub, that no
// loaded image's import sections hold a real function, and (AppKit loaded) that the slots NSBeep's own calls go through
// (decoded from its code: the shared cache keeps them in a GOT region outside AppKit's sections) hold the stubs. If not,
// the program stops (exit 6) before any check can sound (on a GitHub runner it only warns). At exit, if anything was
// swallowed, it prints each one (what, and the last check the suite had named) and the program fails (exit 5, or the
// nonzero code it was already exiting with; exit() is interposed to know it): a check that would have beeped is a bug to
// read in text, not to hear. QC_SILENCE_PROBE=1 reports instead of stopping.
//
// API (found with dlsym, so a program without this library simply doesn't find it):
//   int  qc_silence_armed(void)                1 when the guard holds
//   int  qc_silence_interposed(void)           1 when interposing is on (the program's own calls reach the stubs)
//   int  qc_silence_count(void)                what was swallowed so far
//   void qc_silence_reset(void)                forget it (the self-test only)
//   void qc_silence_region(const char *name)   the check that just ran, for the report

#include <AudioToolbox/AudioServices.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <mach-o/loader.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/lock.h>
#include <ptrauth.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// CoreGraphics re-exports these from SkyLight (SLDisplayDefaultVisualBell, SLDisplayVisualBell): the same addresses, so
// interposing the public names reaches AppKit's imports of the SkyLight ones, without linking a private framework
extern int CGDisplayDefaultVisualBell(void);
extern int CGDisplayVisualBell(void);   // its arguments are unknown and unused here

// ── the record ──

#define QC_MAX 64
static _Atomic int qc_count;
static struct { const char *what; unsigned int sound; char region[200]; } qc_seen[QC_MAX];
static char qc_region_now[200] = "(before the first check)";
static os_unfair_lock qc_region_lock = OS_UNFAIR_LOCK_INIT;   // the region is set on the main thread, read by any
static int qc_armed_ok, qc_interposed_ok;

void qc_silence_region(const char *name) {
    if (!name) return;
    os_unfair_lock_lock(&qc_region_lock);
    strlcpy(qc_region_now, name, sizeof qc_region_now);
    os_unfair_lock_unlock(&qc_region_lock);
}

int qc_silence_count(void) { return atomic_load(&qc_count); }
void qc_silence_reset(void) { atomic_store(&qc_count, 0); }
int qc_silence_armed(void) { return qc_armed_ok; }
/// 1 when dyld interposing is on (this program's own calls reach the stubs), whether or not NSBeep's path was proven
int qc_silence_interposed(void) { return qc_interposed_ok; }

static void qc_swallow(const char *what, unsigned int sound) {
    char region[200];
    os_unfair_lock_lock(&qc_region_lock);
    strlcpy(region, qc_region_now, sizeof region);
    os_unfair_lock_unlock(&qc_region_lock);
    int n = atomic_fetch_add(&qc_count, 1);
    if (n < QC_MAX) {
        qc_seen[n].what = what;
        qc_seen[n].sound = sound;
        strlcpy(qc_seen[n].region, region, sizeof qc_seen[n].region);
    }
    // in the suite's own output, in order (Swift's print writes to this same stdout)
    fflush(stdout);
    fprintf(stdout, "SILENCED %s (sound %u), swallow #%d, after check: %s\n", what, sound, n + 1, region);
    fflush(stdout);
}

// ── the stubs ──

static void qc_PlayAlertSound(SystemSoundID s) { qc_swallow("AudioServicesPlayAlertSound", s); }
static void qc_PlaySystemSound(SystemSoundID s) { qc_swallow("AudioServicesPlaySystemSound", s); }
static void qc_PlayAlertSoundWithCompletion(SystemSoundID s, void (^done)(void)) {
    qc_swallow("AudioServicesPlayAlertSoundWithCompletion", s);
    if (done) dispatch_async(dispatch_get_main_queue(), done);
}
static void qc_PlaySystemSoundWithCompletion(SystemSoundID s, void (^done)(void)) {
    qc_swallow("AudioServicesPlaySystemSoundWithCompletion", s);
    if (done) dispatch_async(dispatch_get_main_queue(), done);
}
static void qc_PlaySystemSoundWithOptions(SystemSoundID s, CFDictionaryRef options, void (^done)(void)) {
    (void)options;
    qc_swallow("AudioServicesPlaySystemSoundWithOptions", s);
    if (done) dispatch_async(dispatch_get_main_queue(), done);
}
static void qc_StartSystemSound(SystemSoundID s) { qc_swallow("AudioServicesStartSystemSound", s); }
static int qc_DefaultVisualBell(void) { qc_swallow("SLDisplayDefaultVisualBell (screen flash)", 0); return 0; }
static int qc_VisualBell(void) { qc_swallow("SLDisplayVisualBell (screen flash)", 0); return 0; }

// AudioServicesPlaySystemSoundWithOptions isn't in the SDK headers; its address is all the tuple needs
extern void AudioServicesPlaySystemSoundWithOptions(SystemSoundID, CFDictionaryRef, void (^)(void));
extern void AudioServicesStartSystemSound(SystemSoundID);

// The exit status the program asked for, so the report keeps a failure the run already had (exit() is interposed too:
// this image's own call reaches the real one)
static _Atomic int qc_exit_status;
static void qc_exit(int status) {
    atomic_store(&qc_exit_status, status);
    exit(status);
}

#define QC_INTERPOSE(stub, real) \
    __attribute__((used)) static const struct { const void *replacement; const void *replacee; } qc_tuple_##real \
    __attribute__((section("__DATA,__interpose"))) = { (const void *)(uintptr_t)&stub, (const void *)(uintptr_t)&real };

QC_INTERPOSE(qc_PlayAlertSound, AudioServicesPlayAlertSound)
QC_INTERPOSE(qc_PlaySystemSound, AudioServicesPlaySystemSound)
QC_INTERPOSE(qc_PlayAlertSoundWithCompletion, AudioServicesPlayAlertSoundWithCompletion)
QC_INTERPOSE(qc_PlaySystemSoundWithCompletion, AudioServicesPlaySystemSoundWithCompletion)
QC_INTERPOSE(qc_PlaySystemSoundWithOptions, AudioServicesPlaySystemSoundWithOptions)
QC_INTERPOSE(qc_StartSystemSound, AudioServicesStartSystemSound)
QC_INTERPOSE(qc_DefaultVisualBell, CGDisplayDefaultVisualBell)
QC_INTERPOSE(qc_VisualBell, CGDisplayVisualBell)
QC_INTERPOSE(qc_exit, exit)

// ── Objective-C: NSSound -play, -noResponderFor: ──

static BOOL qc_soundPlay(id self, SEL _cmd) { (void)self; (void)_cmd; qc_swallow("-[NSSound play]", 0); return NO; }

static void qc_noResponder(id self, SEL _cmd, SEL event) {
    (void)self; (void)_cmd;
    // AppKit beeps here for an unhandled keyDown: only; anything else it ignores, as this does
    if (event == sel_registerName("keyDown:")) qc_swallow("-[NSResponder noResponderFor: keyDown:] (an unhandled key)", 0);
}

static void qc_patchObjC(void) {
    Class sound = objc_getClass("NSSound");
    if (sound) {
        Method m = class_getInstanceMethod(sound, sel_registerName("play"));
        if (m) method_setImplementation(m, (IMP)qc_soundPlay);
    }
    SEL nr = sel_registerName("noResponderFor:");
    const char *classes[] = { "NSResponder", "NSWindow", "NSPanel", "NSApplication" };
    for (size_t i = 0; i < sizeof classes / sizeof *classes; i++) {
        Class c = objc_getClass(classes[i]);
        if (!c) continue;
        Method m = class_getInstanceMethod(c, nr);
        if (m) method_setImplementation(m, (IMP)qc_noResponder);   // the inherited one or its own: either way, no beep
    }
}

// ── the guard ──

static const void *qc_strip(const void *p) {
#if __has_feature(ptrauth_calls)
    return ptrauth_strip(p, ptrauth_key_asia);
#else
    return (const void *)((uintptr_t)p & 0x00007FFFFFFFFFFFull);   // the address bits; a signed pointer's PAC is above
#endif
}

/// The import slots a function's first `limit` instructions call through: each `bl` whose target is a stub (adrp; add or
/// ldr; ...; br/braa) gives the slot that stub loads. The shared cache keeps these slots in a GOT region of its own, not
/// in the image's sections, so this is how to see where NSBeep's calls really go. Returns how many it found.
static int qc_callSlots(const void *fn, const void **slots, int max, int limit) {
    if (!fn) return 0;
    const uint32_t *code = (const uint32_t *)qc_strip(fn);
    int found = 0;
    for (int i = 0; i < limit && found < max; i++) {
        uint32_t insn = code[i];
        if ((insn & 0xFC000000u) != 0x94000000u) continue;                            // bl imm26
        int64_t off = (int64_t)(insn & 0x03FFFFFFu);
        if (off & 0x02000000) off -= 0x04000000;
        const uint32_t *stub = code + i + off;
        uint32_t a = stub[0];
        if ((a & 0x9F000000u) != 0x90000000u) continue;                                // adrp
        uint32_t reg = a & 31;
        int64_t imm = (int64_t)((((a >> 5) & 0x7FFFFu) << 2) | ((a >> 29) & 3));
        if (imm & (1 << 20)) imm -= (1 << 21);
        uintptr_t base = ((uintptr_t)stub & ~(uintptr_t)0xFFF) + (uintptr_t)(imm << 12);
        for (int k = 1; k < 3; k++) {
            uint32_t b = stub[k];
            if ((b & 0xFF800000u) == 0x91000000u && ((b >> 5) & 31) == reg) {          // add xD, xN, #imm12{, lsl 12}
                uintptr_t add = (b >> 10) & 0xFFFu;
                base += (b & 0x00400000u) ? (add << 12) : add;
                reg = b & 31;
            } else if ((b & 0xFFC00000u) == 0xF9400000u && ((b >> 5) & 31) == reg) {   // ldr xT, [xN, #imm12*8]
                slots[found++] = (const void *)(base + ((uintptr_t)((b >> 10) & 0xFFFu) << 3));
                break;
            } else break;
        }
    }
    return found;
}

struct qc_pair { const char *name; const void *real; const void *stub; };

/// Counts, in one image's import tables, the slots that hold `real` and those that hold `stub`.
static void qc_scanImage(const struct mach_header_64 *mh, const struct qc_pair *pairs, size_t n, int *realHits, int *stubHits) {
    const struct load_command *lc = (const struct load_command *)(mh + 1);
    intptr_t slide = 0;
    // the slide: this image's __TEXT vmaddr against where it is
    const struct load_command *scan = lc;
    for (uint32_t i = 0; i < mh->ncmds; i++, scan = (const struct load_command *)((const char *)scan + scan->cmdsize)) {
        if (scan->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)scan;
            if (strcmp(seg->segname, "__TEXT") == 0) { slide = (intptr_t)mh - (intptr_t)seg->vmaddr; break; }
        }
    }
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
        const struct section_64 *sect = (const struct section_64 *)(seg + 1);
        for (uint32_t s = 0; s < seg->nsects; s++, sect++) {
            const char *nm = sect->sectname;
            if (strncmp(nm, "__got", 16) != 0 && strncmp(nm, "__auth_got", 16) != 0 &&
                strncmp(nm, "__la_symbol_ptr", 16) != 0 && strncmp(nm, "__nl_symbol_ptr", 16) != 0) continue;
            const void *const *slot = (const void *const *)(sect->addr + slide);
            size_t count = sect->size / sizeof(void *);
            for (size_t k = 0; k < count; k++) {
                const void *v = qc_strip(slot[k]);
                if (!v) continue;
                for (size_t j = 0; j < n; j++) {
                    if (v == pairs[j].real) realHits[j]++;
                    else if (v == pairs[j].stub) stubHits[j]++;
                }
            }
        }
    }
}

static const struct mach_header_64 *qc_self;

static int qc_check(char *why, size_t whyLen) {
    // the real functions: this image's own references are the one place dyld doesn't interpose
    const struct qc_pair pairs[] = {
        { "AudioServicesPlayAlertSound", qc_strip((const void *)&AudioServicesPlayAlertSound), qc_strip((const void *)&qc_PlayAlertSound) },
        { "AudioServicesPlaySystemSound", qc_strip((const void *)&AudioServicesPlaySystemSound), qc_strip((const void *)&qc_PlaySystemSound) },
        { "AudioServicesPlayAlertSoundWithCompletion", qc_strip((const void *)&AudioServicesPlayAlertSoundWithCompletion), qc_strip((const void *)&qc_PlayAlertSoundWithCompletion) },
        { "AudioServicesPlaySystemSoundWithCompletion", qc_strip((const void *)&AudioServicesPlaySystemSoundWithCompletion), qc_strip((const void *)&qc_PlaySystemSoundWithCompletion) },
        { "AudioServicesPlaySystemSoundWithOptions", qc_strip((const void *)&AudioServicesPlaySystemSoundWithOptions), qc_strip((const void *)&qc_PlaySystemSoundWithOptions) },
        { "AudioServicesStartSystemSound", qc_strip((const void *)&AudioServicesStartSystemSound), qc_strip((const void *)&qc_StartSystemSound) },
        { "SLDisplayDefaultVisualBell", qc_strip((const void *)&CGDisplayDefaultVisualBell), qc_strip((const void *)&qc_DefaultVisualBell) },
        { "SLDisplayVisualBell", qc_strip((const void *)&CGDisplayVisualBell), qc_strip((const void *)&qc_VisualBell) },
    };
    const size_t n = sizeof pairs / sizeof *pairs;
    // dlsym answers with the interposed address when interposing is on
    void *viaDlsym = dlsym(RTLD_DEFAULT, "AudioServicesPlayAlertSound");
    if (!viaDlsym || qc_strip(viaDlsym) != pairs[0].stub) {
        snprintf(why, whyLen, "dlsym(AudioServicesPlayAlertSound) is %p, not the stub %p: interposing is off", viaDlsym, pairs[0].stub);
        return 0;
    }
    // every image's own import sections (the program, its libraries, anything outside the shared cache)
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const struct mach_header_64 *mh = (const struct mach_header_64 *)_dyld_get_image_header(i);
        if (!mh || mh == qc_self || mh->magic != MH_MAGIC_64) continue;
        int realHits[8] = {0}, stubHits[8] = {0};
        qc_scanImage(mh, pairs, n, realHits, stubHits);
        for (size_t j = 0; j < n; j++) {
            if (realHits[j]) {
                snprintf(why, whyLen, "%s still imports the real %s", _dyld_get_image_name(i), pairs[j].name);
                return 0;
            }
        }
    }
    // NSBeep's own path (when AppKit is loaded): the slots its calls go through hold the stubs, never the real
    // functions, and one of them is an audio stub (whichever AudioServices call this macOS's NSBeep makes). Read, never
    // called.
    const void *beep = dlsym(RTLD_DEFAULT, "NSBeep");
    if (beep) {
        const void *slots[16];
        int found = qc_callSlots(beep, slots, 16, 64), audio = 0;
        for (int s = 0; s < found; s++) {
            const void *v = qc_strip(*(const void *const *)slots[s]);
            for (size_t j = 0; j < n; j++) {
                if (v == pairs[j].real) {
                    snprintf(why, whyLen, "NSBeep still calls the real %s (slot %p)", pairs[j].name, slots[s]);
                    return 0;
                }
                if (v == pairs[j].stub && j < 6) audio++;   // pairs 0-5 are the AudioServices calls
            }
        }
        if (audio == 0) {
            snprintf(why, whyLen, "none of NSBeep's %d call slots holds an AudioServices stub (has NSBeep changed?)", found);
            return 0;
        }
    }
    return 1;
}

// ── the end ──

static void qc_report(void) {
    int n = atomic_load(&qc_count);
    if (n == 0) return;
    fflush(stdout);
    printf("FAIL silence: %d alert sound(s) or screen flash(es) swallowed (each would have sounded on the operator's Mac):\n", n);
    for (int i = 0; i < n && i < QC_MAX; i++)
        printf("  #%d %s (sound %u), after check: %s\n", i + 1, qc_seen[i].what, qc_seen[i].sound, qc_seen[i].region);
    if (n > QC_MAX) printf("  ... and %d more\n", n - QC_MAX);
    fflush(stdout);
    int status = atomic_load(&qc_exit_status);
    _exit(status != 0 ? status : 5);    // a run that already failed keeps its own code
}

__attribute__((constructor)) static void qc_start(void) {
    Dl_info info;
    if (dladdr((const void *)&qc_start, &info)) qc_self = (const struct mach_header_64 *)info.dli_fbase;
    qc_patchObjC();
    char why[512] = "";
    void *viaDlsym = dlsym(RTLD_DEFAULT, "AudioServicesPlayAlertSound");
    qc_interposed_ok = viaDlsym && qc_strip(viaDlsym) == qc_strip((const void *)&qc_PlayAlertSound);
    qc_armed_ok = qc_check(why, sizeof why);
    atexit(qc_report);
    if (qc_armed_ok) return;
    // a hosted CI runner has no one to hear it: say so and go on (the counter still fails what it catches)
    const char *ci = getenv("GITHUB_ACTIONS");
    if (getenv("QC_SILENCE_PROBE") || (ci && strcmp(ci, "true") == 0)) {
        fprintf(stderr, "silence: not armed (%s)\n", why);
        return;
    }
    const char *msg =
        "GUARD FAIL silence: this check program could play the alert sound, so it stopped before any check ran (nothing\n"
        "  was sent, nothing sounded). Why: %s.\n"
        "  What to do: run Checks/silence.sh, which says the same and checks the silencer alone. If interposing is off, the\n"
        "  binary isn't linking libqcsilence.dylib as a needed library (Checks/silence/build.sh, silence_link) or runs with\n"
        "  DYLD restrictions (hardened runtime, a restricted entitlement). If NSBeep's slots are named, a new macOS changed\n"
        "  NSBeep: see what it calls (lldb, disassemble -n NSBeep, without calling it) and update Checks/silence/silence.c.\n";
    fprintf(stderr, msg, why);
    printf(msg, why);
    fflush(stdout);
    _exit(6);
}
